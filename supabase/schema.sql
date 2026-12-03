-- Secret Santa database setup.
-- Already applied to the live project; kept here so it can be re-created.
-- Who drew whom lives in `picks`, which each person can only read for themselves.

-- ---------- Tables ----------
create table public.config (
  id      int primary key default 1 check (id = 1),
  owner   uuid references auth.users on delete set null,
  name    text not null default '' check (char_length(name) <= 60),
  budget  text not null default '' check (char_length(budget) <= 20),
  date    text not null default '' check (char_length(date) <= 30),
  phase   text not null default 'inscriptions' check (phase in ('inscriptions', 'pige')),
  round   int  not null default 0
);
insert into public.config (id) values (1);

create table public.members (
  user_id    uuid primary key default auth.uid() references auth.users on delete cascade,
  prenom     text not null check (char_length(btrim(prenom)) between 1 and 30),
  buddy      text not null default 'biscuit'
             check (buddy in ('biscuit', 'neige', 'renne', 'pingouin', 'ourson', 'sapin', 'grenouille', 'grincheux')),
  joined_at  timestamptz not null default now(),
  drew_round int not null default 0
);
create unique index members_prenom_key on public.members (lower(btrim(prenom)));

create table public.wishlists (
  user_id    uuid primary key default auth.uid() references auth.users on delete cascade,
  items      jsonb not null default '[]'::jsonb
             check (jsonb_typeof(items) = 'array' and jsonb_array_length(items) <= 40),
  updated_at timestamptz not null default now()
);

create table public.picks (
  round    int  not null,
  giver    uuid not null references auth.users on delete cascade,
  receiver uuid not null references auth.users on delete cascade,
  primary key (round, giver),
  unique (round, receiver)
);

-- ---------- Helpers (bypass RLS, read-only) ----------
create function public.is_organizer() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.config where id = 1 and owner = auth.uid());
$$;

create function public.current_phase() returns text
language sql stable security definer set search_path = '' as $$
  select phase from public.config where id = 1;
$$;

create function public.my_receiver() returns uuid
language sql stable security definer set search_path = '' as $$
  select p.receiver from public.picks p join public.config c on c.id = 1
  where p.giver = auth.uid() and p.round = c.round and c.phase = 'pige';
$$;

-- ---------- Row level security ----------
alter table public.config    enable row level security;
alter table public.members   enable row level security;
alter table public.wishlists enable row level security;
alter table public.picks     enable row level security;

revoke all on public.config, public.members, public.wishlists, public.picks from anon, authenticated;

-- config: everyone signed in reads it; only the organizer edits the event details
grant select on public.config to authenticated;
grant update (name, budget, date) on public.config to authenticated;
create policy "config read"   on public.config for select to authenticated using (true);
create policy "config update" on public.config for update to authenticated
  using (owner = auth.uid()) with check (owner = auth.uid());

-- members: everyone signed in sees the family; you manage your own row
grant select on public.members to authenticated;
grant insert (user_id, prenom, buddy) on public.members to authenticated;
grant update (prenom, buddy) on public.members to authenticated;
grant delete on public.members to authenticated;
create policy "members read"   on public.members for select to authenticated using (true);
create policy "members join"   on public.members for insert to authenticated
  with check (user_id = auth.uid() and public.current_phase() = 'inscriptions');
create policy "members edit"   on public.members for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "members remove" on public.members for delete to authenticated
  using ((user_id = auth.uid() or public.is_organizer()) and public.current_phase() = 'inscriptions');

-- wishlists: yours, the one of the person you drew, and the organizer (for the preview)
grant select on public.wishlists to authenticated;
grant insert (user_id, items) on public.wishlists to authenticated;
grant update (user_id, items) on public.wishlists to authenticated;
create policy "wishlists read" on public.wishlists for select to authenticated
  using (user_id = auth.uid() or user_id = public.my_receiver() or public.is_organizer());
create policy "wishlists add"  on public.wishlists for insert to authenticated
  with check (user_id = auth.uid());
create policy "wishlists edit" on public.wishlists for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- picks: you only ever see your own; written only by draw_name()
grant select on public.picks to authenticated;
create policy "picks read own" on public.picks for select to authenticated
  using (giver = auth.uid());

-- ---------- Actions ----------
-- The first person to press "I'm the organizer" becomes the organizer.
create function public.claim_organizer() returns boolean
language sql volatile security definer set search_path = '' as $$
  update public.config set owner = auth.uid() where id = 1 and owner is null and auth.uid() is not null;
  select exists (select 1 from public.config where id = 1 and owner = auth.uid());
$$;

create function public.start_draw() returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not public.is_organizer() then raise exception 'not_organizer'; end if;
  if (select count(*) from public.members) < 3 then raise exception 'need_three'; end if;
  update public.config set phase = 'pige', round = round + 1 where id = 1 and phase = 'inscriptions';
end $$;

create function public.reset_draw() returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not public.is_organizer() then raise exception 'not_organizer'; end if;
  update public.config set phase = 'inscriptions' where id = 1;
end $$;

-- Draw a name for the caller. Locks the config row so two people can't draw at once.
-- Nobody draws themselves, and the last person is never left with only their own name.
create function public.draw_name() returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  r int; ph text;
  others uuid[]; free uuid[];
  cand uuid;
begin
  if me is null then raise exception 'not_signed_in'; end if;
  select c.round, c.phase into r, ph from public.config c where c.id = 1 for update;
  if ph <> 'pige' then raise exception 'draw_closed'; end if;
  if not exists (select 1 from public.members where user_id = me) then raise exception 'not_member'; end if;

  select receiver into cand from public.picks where round = r and giver = me;
  if found then return cand; end if;

  others := array(select m.user_id from public.members m
                  where m.user_id <> me
                    and not exists (select 1 from public.picks p where p.round = r and p.giver = m.user_id));
  free   := array(select m.user_id from public.members m
                  where not exists (select 1 from public.picks p where p.round = r and p.receiver = m.user_id));

  select c into cand from unnest(free) as c
  where c <> me
    and not (cardinality(others) = 1 and array_remove(free, c) = others)
  order by random() limit 1;

  if cand is null then raise exception 'nobody_left'; end if;
  insert into public.picks (round, giver, receiver) values (r, me, cand);
  update public.members set drew_round = r where user_id = me;
  return cand;
end $$;

revoke execute on function public.is_organizer(), public.current_phase(), public.my_receiver(),
  public.claim_organizer(), public.start_draw(), public.reset_draw(), public.draw_name() from public, anon;
grant execute on function public.is_organizer(), public.current_phase(), public.my_receiver(),
  public.claim_organizer(), public.start_draw(), public.reset_draw(), public.draw_name() to authenticated;

-- ---------- Live updates ----------
alter publication supabase_realtime add table public.config, public.members, public.wishlists, public.picks;

-- ---------- Wish-list photos ----------
-- Public bucket with unguessable file names; each person writes only to their own folder.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('photos', 'photos', true, 5242880, array['image/jpeg', 'image/png', 'image/gif', 'image/webp']);

create policy "photos read own"   on storage.objects for select to authenticated
  using (bucket_id = 'photos' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "photos upload own" on storage.objects for insert to authenticated
  with check (bucket_id = 'photos' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "photos delete own" on storage.objects for delete to authenticated
  using (bucket_id = 'photos' and (storage.foldername(name))[1] = auth.uid()::text);

-- ---------- Locked wish-list ideas ----------
create function public.keep_locked_items() returns trigger
language plpgsql set search_path = '' as $$
begin
  if exists (
    select 1 from jsonb_array_elements(old.items) o
    where (o ->> 'locked')::boolean is true
      and not exists (select 1 from jsonb_array_elements(new.items) n where n = o)
  ) then
    raise exception 'locked_item';
  end if;
  return new;
end $$;
create trigger wishlists_keep_locked before update on public.wishlists
  for each row execute function public.keep_locked_items();

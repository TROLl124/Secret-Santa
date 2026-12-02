# Secret Santa

A cozy, storybook-style Secret Santa page for the family: everyone signs in with their first name and a secret word, picks a little character, draws a name in secret, and keeps a wish list (with links and photos) that only their Secret Santa can read.

## How it runs

- **`index.html`** is the whole site: a single static page, hosted on Vercel.
- **Supabase** (project `tmbnpjxdxsorxzjjleuc`) stores everything and handles sign-in.
- **`supabase/schema.sql`** is the database setup. It has already been applied to the project; it's kept here so the database can be re-created.

The draw happens inside the database (`draw_name()`), and each person can only read their own pick, so nobody, not even the organizer, can see who drew whom from the site.

## Features

- Sign in with a first name + secret word (no emails, so no email limits)
- Sign up with a first name and one of six hand-drawn characters
- The first person to tap "I'm the organizer" runs the event
- Organizer corner: event name, budget, date, open/restart the draw, remove people
- Secret draw (nobody can draw themselves, and the last person is never left with only their own name)
- Wish lists with links and photos, visible only to the person who drew you (and the organizer, for the preview)
- "See it like the family" and "Pretend I drew" preview modes for the organizer
- Countdown to Christmas, live updates

## Supabase settings to check

- **Authentication → Sign In / Providers → Email**: "Confirm email" must be **off**. Sign-in uses a first name + secret word, turned into a made-up address that never receives mail.

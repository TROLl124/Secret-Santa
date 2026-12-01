# Secret Santa

A cozy, storybook-style Secret Santa page for the family: everyone signs up with a little character, draws a name in secret, and keeps a wish list (with links and photos) that only their Secret Santa can read.

## How it runs

This page is built as a **claude.ai artifact**. It relies on the artifact runtime (`window.claude.use("db" | "user" | "assets")`) for sign-in, the shared database and photo uploads, so it only works when opened from its claude.ai link. Opened anywhere else, it shows a message asking you to open it on claude.ai.

## Features

- Sign up with a first name and one of six hand-drawn characters
- Organizer corner: event name, budget, date, open/restart the draw, remove people
- Secret draw (nobody can draw themselves, and the last person is never left with only their own name)
- Wish lists with links and photos, visible only to the person who drew you
- "See it like the family" preview mode for the organizer
- Countdown to Christmas

---
name: run-app
description: Launch Spot2Fish locally (Rails server + esbuild/Sass watchers) and log in. Use when asked to run, start, or manually exercise the app.
---

# Run the app

```bash
bin/dev
```

Runs `Procfile.dev` via foreman: Rails server on http://localhost:3000, plus `yarn build --watch` (JS) and `yarn build:css --watch` (SCSS). Assets are bundled into `app/assets/builds/` — if the UI looks unstyled or JS is stale, the watchers aren't running.

## Prerequisites

- PostgreSQL and Redis must be running (Redis backs ActiveJob and rack-attack).
- First run: `bin/setup`, or `bin/rails db:seed` to (re)seed dev data — all seeded users have password `password`.

## Logging in (dev only)

`/users/sign_in` shows passwordless **Log in as admin / Log in as user** buttons (`DevSessionsController`, `POST /dev/login`). Use these instead of typing credentials. Not mounted in production.

## Notes

- Skipper AI calls go through `AzureService`; without Azure env vars, expect AI features to fail gracefully — don't debug that as a regression.
- One-off pages can be smoke-tested with `bin/rails server` alone only if assets were already built (`yarn build && yarn build:css`).

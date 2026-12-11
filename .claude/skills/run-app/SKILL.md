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
- First run: `bin/setup`, or `bin/rails db:seed` to (re)seed dev data — all seeded users have password `password`. Seeding is idempotent and deterministic (fixed random seed): re-running it skips the bulk demo data and re-asserts the QA fixtures below.

## QA fixtures (for agents and manual checks)

`db/seeds/qa_fixtures.rb` creates a fixed cast you can log in as (password `password`) and assert against. Keep this list in step with that file.

| Record | What it is |
| --- | --- |
| `qa-angler@spot2fish.test` ("QA Angler") | Main user. Follows and is followed by QA Friend. Onboarding tour already seen. |
| `qa-friend@spot2fish.test` ("QA Friend") | Second user, for privacy and social checks. |
| `qa-admin@spot2fish.test` ("QA Admin") | Admin, for `/admin` and the reports queue. |
| QA Private Honey Hole (Tampa, FL) | Angler's private spot: QA Friend must only ever see fuzzed coordinates, or nothing. |
| QA Shared Creek (Orlando, FL) | Angler's spot shared with QA Friend. |
| QA Public Pier (St. Petersburg, FL) | Angler's public spot; appears on public pages. |
| Two Largemouth Bass catches | One public (5.5 lb, 21 in, at the pier), one private (at the honey hole). |
| QA Weekend Trip | Both users, pier and creek, starts 7 days from seeding. |
| Post `seed_key: qa:post` | Angler's post with a comment from QA Friend. |
| Post `seed_key: qa:reported-post` | Friend's post reported by Angler: hidden from the feed, pending in `/admin/reports`. |

The dev "Log in as user" button picks the first non-admin user, not QA Angler; sign in with the form to act as a specific fixture.

## Logging in (dev only)

`/users/sign_in` shows passwordless **Log in as admin / Log in as user** buttons (`DevSessionsController`, `POST /dev/login`). Use these instead of typing credentials. Not mounted in production.

## Notes

- Skipper AI calls go through `AzureService`; without Azure env vars, expect AI features to fail gracefully — don't debug that as a regression.
- One-off pages can be smoke-tested with `bin/rails server` alone only if assets were already built (`yarn build && yarn build:css`).

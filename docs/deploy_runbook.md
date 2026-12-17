# Deploy runbook

The ordered procedure for deploying `main` to production and for undoing a
deploy. Written to be followed by an agent without a human: every step is a
command and a condition. `<app>` is the production app's name, `<host>` its
public hostname, `<remote>` the git remote that deploys it. None of them is
written here on purpose (the repository is public); the app name is in the
Settings table of `docs/agent_workflow.md`.

Who may run it: deploying and rolling back change production, so they need the
owner's say-so for that deploy. `main` auto-deploys (Heroku GitHub integration,
waiting for CI), and the owner has given the feature loop's `release-watcher`
standing say-so for exactly two levers after a failed release of a card it is
watching: `bin/release-watch rollback` to the release before it, and
`bin/release-watch flag-off` for that card's flag (`docs/agent_workflow.md`,
step 8b). Nothing else here is run by an agent on its own.

## What makes a rollback safe

A platform rollback puts the previous release's **code and config vars** back.
It does **not** touch the database: the schema stays where the newer release's
migrations put it. So the rule for every migration is that the previous
release must keep working on the new schema, and that is tested, not assumed:

| Check | Where | What it proves |
| --- | --- | --- |
| Rollback safety | `.github/workflows/rollback-safety.yml`, `script/rollback_safety.rb` | The release named in `db/rollback_safety.yml` (what production runs) is booted in production mode on a database migrated to the branch's schema and used over HTTP: sign in, feed, create and edit spots, create trips with spots, post, comment, like, follow, log a catch, admin pages, unsubscribe, account deletion. Then old and new run side by side: sessions, remember-me cookies, CSRF tokens, flash messages and cache entries written by one work in the other, and each reads what the other wrote. Any 5xx or schema-shaped exception fails it. |
| Round trip | same workflow, last step; `spec/migrations/rollback_roundtrip_spec.rb` | Every migration newer than the deployed release rolls back (to exactly the old `db/schema.rb`) and forward again on a seeded database, or is listed as irreversible with a reason in `db/rollback_safety.yml`. |
| Unattended migrations | `spec/migrations/join_table_constraints_spec.rb`; `.github/workflows/upgrade-path.yml` | The constraint migrations clean up the rows they forbid and can be re-run after a failure part-way; the deployed schema with data migrates to the branch with the release command. |
| The platform build | `.github/workflows/heroku-build.yml` | The app builds with the platform's buildpacks and the result boots. |

If `Rollback safety` is red on `main`, **do not deploy**: the deploy could not
be undone by a rollback. Fix the migration so the old code tolerates it (a
column default, a nullable column, a constraint added in a later release) and
deploy when it is green.

## 1. Pre-flight

Stop at the first condition that does not hold.

1. `main` is what you intend to ship and every check on its head commit is green,
   including `Rollback safety`:

   ```bash
   git fetch origin && git log -1 --format='%H %s' origin/main
   gh api "repos/{owner}/{repo}/commits/$(git rev-parse origin/main)/check-runs" \
     --jq '.check_runs[] | select(.conclusion != "success" and .conclusion != "skipped") | .name'
   ```

   The second command must print nothing.

2. Production runs the release the rollback check was run against:

   ```bash
   heroku releases -a <app> -n 5          # note the newest version, vN: the rollback target
   grep deployed_release db/rollback_safety.yml
   ```

   The commit in the newest `Deploy` line must be the start of
   `deployed_release`. If production runs something else, set
   `deployed_release` and `deployed_schema_version` to it in a PR, let
   `Rollback safety` run, and start again.

3. No config var that breaks the rollback target is set. The release named in
   `db/rollback_safety.yml` loads a Puma plugin it does not have whenever
   `SOLID_QUEUE_IN_PUMA` is set, to any value, and then does not boot
   (`script/rollback_safety.rb` asserts this while it is true):

   ```bash
   heroku config -a <app> | grep -c '^SOLID_QUEUE_IN_PUMA' # must print 0
   ```

   Do not set `SOLID_QUEUE_IN_PUMA` until `deployed_release` is a release that
   has Solid Queue. `ACTIVE_JOB_QUEUE_ADAPTER`, `SKIP_STORAGE_VERIFY`,
   `ALLOWED_HOSTS`, `APP_HOST` and `SENTRY_TRACES_SAMPLE_RATE` are ignored by
   the old release (the check boots it with all of them set).

4. Do not set new config vars before the push. Leave `ALLOWED_HOSTS` and
   `APP_HOST` for step 4: a var set now would be carried into a rollback target
   made after it, and nothing in this deploy needs one.

5. The platform can build the Ruby in `.ruby-version` (`heroku stack -a <app>`
   shows the stack; the build fails cleanly, before anything changes, if not).

6. Take a database backup. The constraint migrations delete rows (see step 3),
   and a backup is the only way to get them back:

   ```bash
   heroku pg:backups:capture -a <app>
   heroku pg:backups -a <app> | head -5   # the new backup must show "Completed"
   ```

7. Record the starting state for the post-deploy comparison:

   ```bash
   heroku pg:psql -a <app> -c "SELECT (SELECT count(*) FROM users) users, (SELECT count(*) FROM spots) spots,
     (SELECT count(*) FROM trips) trips, (SELECT count(*) FROM user_spots) user_spots,
     (SELECT count(*) FROM spot_trips) spot_trips, (SELECT count(*) FROM trip_users) trip_users,
     (SELECT count(*) FROM email_prospects) email_prospects"
   ```

## 2. The push

```bash
git push <remote> origin/main:main
```

If the app deploys `main` automatically from GitHub (the Settings table says
whether it does), merging was the push: watch the build instead with
`heroku releases -a <app> -n 3` until a new `Deploy` line appears (agents:
`bin/release-watch released <sha>`).

One deploy at a time. Do not push again while a release phase is running.

## 3. What the release phase does

The `Procfile` runs `bundle exec rails storage:verify db:migrate` before the new
code serves a request. If it fails, the release is discarded and the previous
code keeps serving; nothing has to be rolled back.

1. `storage:verify` round-trips a file through the Azure container, fetches a
   signed URL and looks for the most recent stored files. A failure prints
   `storage:verify FAILED, release aborted and nothing was changed: <reason>`.
   Fix the storage credentials; only if the reason is a false alarm, see
   "Levers" below.
2. `db:migrate` runs the pending migrations. For the first deploy after
   `954fc19` that is 15:
   - five lookup indexes and four unique indexes, built `CONCURRENTLY` (no
     write lock);
   - thirteen new, empty `solid_queue_*` tables;
   - new nullable columns `catches.trophy_revoked_at`, `trips.creator_id`,
     `users.locked_at`, and `users.failed_attempts` (NOT NULL, default 0);
   - NOT NULL and cascading foreign keys on `spot_trips` and `trip_users`,
     NOT NULL on `email_prospects.email`;
   - one data rewrite: spots whose `state` is a legacy two-letter US code
     ("FL", "tx") get the full state name and a new `updated_at`, 1,000 rows a
     statement (`NormalizeLegacySpotStateCodes`; it logs the count). Those
     spots then appear under their state's hub on `/fishing-spots`. Nothing
     else on a spot changes, and URLs stay the same.

   The constraint migrations **delete** what the constraints forbid and log a
   count per step (never row data): join rows with a NULL id, join rows
   pointing at a deleted spot, trip or user, duplicate `user_spots`,
   `spot_trips` and `trip_users` rows (one of each is kept), email prospects
   with no email, and duplicate email prospects (merged into the oldest row).

   Every migration is safe to run again. If the release phase dies part-way,
   push again (or `heroku releases:retry -a <app>`): finished steps are skipped
   and an `INVALID` index left by an interrupted concurrent build is dropped
   and rebuilt, by the constraint migrations and by the lookup-index ones.

   Every statement that needs an exclusive lock on a live table waits at most
   a few seconds for it and then tries again, so a long-running query cannot
   make a migration queue traffic behind itself. A release that fails with
   `lock timeout` after its retries has changed nothing it will not skip next
   time: push again.

Read the release log and keep the `removed N row(s)` lines for the release
notes:

```bash
heroku releases:output -a <app>
```

## 4. Post-deploy checks

Run all of them. A failure in 1 to 5 is a stop condition (section 5).

1. The app answers:

   ```bash
   curl -fsS -o /dev/null -w '%{http_code}\n' https://<host>/up        # 200
   curl -s  -o /dev/null -w '%{http_code}\n' http://<host>/            # 301 (to https)
   curl -fsS -o /dev/null -w '%{http_code}\n' https://<host>/          # 200
   curl -fsS -o /dev/null -w '%{http_code}\n' https://<host>/fishing-spots   # 200
   ```

2. The queue runs inside the web process. The boot log has one of each of
   `Started Supervisor(async)`, `Started Worker`, `Started Dispatcher`,
   `Started Scheduler`, and no job is stuck:

   ```bash
   heroku logs -a <app> -n 1500 | grep -E 'SolidQueue.*Started (Supervisor|Worker|Dispatcher|Scheduler)'
   heroku pg:psql -a <app> -c "SELECT count(*) FROM solid_queue_failed_executions"                # 0
   heroku pg:psql -a <app> -c "SELECT count(*) FROM solid_queue_jobs WHERE finished_at IS NULL
     AND scheduled_at < now() - interval '5 minutes'"                                             # 0
   ```

3. The migrations left nothing half-built, and the schema is at `main`'s version:

   ```bash
   heroku pg:psql -a <app> -c "SELECT indexrelid::regclass FROM pg_index WHERE NOT indisvalid"   # no rows
   heroku run -a <app> --no-tty 'rails db:version'   # the version in db/schema.rb
   ```

   An `INVALID` index is the leftover of an interrupted concurrent build. Its
   migration failed, so it is not recorded as run: the next release drops the
   leftover and rebuilds it (constraint and lookup-index migrations alike).
   By hand, if ever needed: `DROP INDEX CONCURRENTLY <name>`, then
   `CREATE INDEX CONCURRENTLY` with the columns `db/schema.rb` gives for that
   name. Both are non-blocking.

4. Row counts: run the query from pre-flight step 7 again. `users`, `spots` and
   `trips` are unchanged or higher. The join tables and `email_prospects` are
   lower by exactly the `removed N row(s)` counts in the release log.

5. The post-deploy gate passes. It runs `bin/post-deploy-check` (which repeats
   check 1 and adds readiness (`/up/ready`: database and migrations, Redis, the
   queue's processes and backlog, recurring tasks, storage; a 503 names the
   failing dependency, see `docs/operations.md`), the deployed revision,
   security headers, assets, cache headers, robots and sitemap) and then the Playwright smoke suite: sign-in,
   the signed-in pages, sign-out and sign-up. Give it the commit that was
   deployed; it waits for that commit to start answering:

   ```bash
   gh workflow run smoke.yml --ref main -f expected_revision="$(git rev-parse origin/main)"
   sleep 20 && gh run watch "$(gh run list --workflow smoke.yml -L 1 --json databaseId --jq '.[0].databaseId')" --exit-status
   ```

6. No new error class in Sentry in the first 15 minutes (events carry the
   release, so filter on the deployed commit), and no request line with
   `"status":500` in `heroku logs -a <app> -n 1500` (logs are JSON, one
   request per line; with `LOG_FORMAT=plain` the line is `Completed 500`).

7. From then on the release is watched without anyone looking: the production
   Sentry uptime monitor on `/up/ready` (a downtime opens a Sentry issue), the
   daily production monitor workflow (`gh run list --workflow monitor.yml -L 7`)
   and the operations check every 10 minutes (Sentry alerts and the
   `operations-check` cron monitor). `docs/operations.md` says what each alarm
   means and the first step for it.

### One-time tasks for this deploy

Run after the checks pass. Each is idempotent and each dry run changes nothing.

| Task | Command | Notes |
| --- | --- | --- |
| Trip creators | `heroku run -a <app> --no-tty 'rails trips:backfill_creators'` then the same with `APPLY=1` in front of `rails` | Fills `creator_id` for single-member trips. Multi-member trips are listed and left without a creator: any member can still delete them, as before. Nothing breaks if this never runs. |
| Trophies held by catches that cannot hold one | `heroku run -a <app> --no-tty 'rails trophies:reevaluate_private'` then with `APPLY=1` | Only a public catch that is not under review (and whose trophy no admin revoked) is trophy-eligible now. The dry run prints how many trophies move or go; `APPLY=1` re-awards them. Until it runs, existing trophies on private or under-review catches stay as they are, shown to nobody but the catch's owner; each also corrects itself the next time a catch of that species is saved or a report on one changes. |
| Founder posts | `heroku run -a <app> --no-tty 'rails founder:backfill'` | Only if the founder's curated posts are missing from the profile (the nightly persona refresh used to replace them). |
| Throttle log pruning | none | `ThrottleLog.prune!` now runs daily from `config/recurring.yml` inside the app. If a platform scheduler entry for `rake throttle_logs:prune` exists it is harmless and can be removed. |
| Mail link host | `heroku config:set -a <app> APP_HOST=<host>` | Optional. Puts every emailed link on the public hostname; unset, Devise links keep using the platform hostname. |
| Host allow-list | `heroku domains -a <app>`, then `heroku config:set -a <app> ALLOWED_HOSTS=<host>,<apex host>,<platform hostname>` | Optional and off by default (unset serves every host). List **every** name the app is reached by: each custom domain, the platform hostname, the host of the smoke suite's base URL, and `APP_HOST`. A missing name gets a 403. Afterwards repeat post-deploy checks 1 and 5; on any 403, `heroku config:unset -a <app> ALLOWED_HOSTS`. |

Setting a config var restarts the app and creates a release. Do it after the
checks, one var at a time, so a problem has one cause.

### After a deploy that stays

Once the release has run clean for a day, make it the rollback baseline: in a
PR, set `deployed_release` (full sha) and `deployed_schema_version` (the
`version:` in that commit's `db/schema.rb`) in `db/rollback_safety.yml`. In the
same PR move `DEPLOYED_SHA` in `bin/ci-upgrade-path` (the `Upgrade path` check, which proves the deployed
schema and data migrate forward) to the same commit. From
then on `Rollback safety` tests every new migration against this release. The
`SOLID_QUEUE_IN_PUMA` rule in pre-flight step 3 then no longer applies (the
check prints `skip` for it): delete that step in the same PR.

## 5. Stop conditions

Stop, do not continue to the next step, and go to section 6 when:

- the build fails or the release phase fails twice with the same error (the old
  code is still serving: nothing to roll back, fix forward);
- `/up` or `/` is not 200 five minutes after the release finished;
- the boot log shows a crash loop (`heroku ps -a <app>` shows `crashed`);
- the post-deploy gate (check 5) fails. A failed check is a failure: run it again
  only when the run itself never started or was cancelled by the platform;
- a new error class appears in Sentry at more than a handful of events, or
  `"status":500` request lines appear for ordinary pages;
- row counts for `users`, `spots` or `trips` dropped;
- jobs are not being worked (check 2) ten minutes after boot.

Never, as part of a deploy or a rollback: run `db:rollback`,
`db:migrate:down` or `db:migrate VERSION=`, drop a table or column by hand,
restore a backup over the live database, or delete rows to make a check pass.
Those need the owner.

## 6. Rollback

Pick the smallest lever that removes the problem.

### Levers that need no rollback

| Symptom | Lever | Effect |
| --- | --- | --- |
| Jobs fail or the queue supervisor destabilises the web process | `heroku config:set -a <app> ACTIVE_JOB_QUEUE_ADAPTER=async` | Jobs run in-process and unqueued, as before Solid Queue. Jobs already stored in `solid_queue_jobs` wait there and run when the var is unset again (`heroku config:unset`). |
| The release phase fails in `storage:verify` although storage works (uploads and existing photos are fine on the running release) | `heroku config:set -a <app> SKIP_STORAGE_VERIFY=1`, push again, then `heroku config:unset -a <app> SKIP_STORAGE_VERIFY` | Skips the storage guard for the releases made while it is set. Do not leave it set. |
| 403 on a legitimate hostname | `heroku config:unset -a <app> ALLOWED_HOSTS` | Every host is served again. |
| One shipped feature misbehaves | `heroku config:set -a <app> FEATURE_<NAME>=off` | The feature's kill switch (`lib/feature_flag.rb`). |

### Code rollback

```bash
heroku releases -a <app> -n 10                 # find vN, the last release before the bad deploy
heroku releases:rollback vN -a <app>
```

This creates a new release with vN's code **and vN's config vars**; the
release phase does not run and the database is not touched. Then:

```bash
heroku ps -a <app>                                                     # web: up
curl -fsS -o /dev/null -w '%{http_code}\n' https://<host>/             # 200 (the old release has no /up)
curl -fsS -o /dev/null -w '%{http_code}\n' https://<host>/fishing-spots # 200
heroku config -a <app> | grep -E '^(ALLOWED_HOSTS|APP_HOST|ACTIVE_JOB_QUEUE_ADAPTER|SKIP_STORAGE_VERIFY|SOLID_QUEUE_IN_PUMA)' # expect nothing
gh workflow run smoke.yml --ref main           # then watch it as in section 4
```

If `SOLID_QUEUE_IN_PUMA` is still listed, unset it at once: the old release
does not boot with it. The other four are ignored by the old release.

Prefer `releases:rollback` to pushing the old commit: it reuses the slug that
was already built, so it does not depend on the platform still building the old
Ruby. (Pushing the old commit also works for the database: the old release
command, `rails db:migrate`, is a no-op on the newer schema. The workflow
checks that too.)

Signed-in visitors stay signed in across the rollback, in both directions, and
forms opened before it still submit (same cookies, CSRF tokens and flash
format; tested side by side).

### What a rollback loses or breaks

Nothing is lost from the tables the old release knows. The rest:

- **Queued jobs.** Jobs the new release stored and had not run yet stay in
  `solid_queue_jobs`; the old release cannot see them and goes back to
  in-memory jobs. They run when a release with Solid Queue is deployed again,
  however late that is. Before redeploying, look, and discard what should not
  be sent late (welcome and notification emails, pushes):

  ```bash
  heroku pg:psql -a <app> -c "SELECT class_name, count(*), min(created_at) FROM solid_queue_jobs
    WHERE finished_at IS NULL GROUP BY 1"
  heroku pg:psql -a <app> -c "DELETE FROM solid_queue_jobs WHERE finished_at IS NULL
    AND created_at < now() - interval '1 hour'"
  ```

  A photo whose moderation job was among them was never screened and stays
  visible; the reports queue is the backstop.
- **Scheduled work stops**: clearing finished jobs, the failed-job sweep and
  the daily throttle-log prune run only under the new release.
- **Protections the new release added are off again**: sign-in lockout after
  ten failures (anyone locked can sign in at once), the HTTP to HTTPS redirect,
  the host allow-list, creator-only trip deletion (any member can delete), the
  eight-character minimum for new passwords, the emails on password or email
  change, the end of spot shares on block, and the tighter throttles.
- **Trophies.** The old release awards trophies to private catches again and
  ignores an admin's removal (`catches.trophy_revoked_at`), so a removed trophy
  can come back on that angler's next catch. After redeploying, run
  `trophies:reevaluate_private` again and re-check the moderation queue.
- **Trips created during the rollback have no creator.** After redeploying, run
  `trips:backfill_creators` again.
- **Rows the constraint migrations deleted stay deleted.** Only the backup from
  pre-flight step 6 has them. They were duplicates, orphans and NULL rows that
  no page showed.
- **Config vars set after vN are gone** (`ALLOWED_HOSTS`, `APP_HOST`, flags).
  Set them again after the next good deploy.
- Not exercised by the automated check, because they need the real services:
  sign-up (it sends mail), photo upload and display through Azure, Skipper
  chat, and push notifications. The storage adapters are covered separately:
  the new adapter reads what the old one wrote (`storage-azurite.yml`), the
  service name in `active_storage_blobs` is unchanged, and the old release
  reads the same container and keys.

### Rolling the schema back (last resort, owner only)

Not part of a rollback: the old release runs on the new schema, so there is no
reason to. If it is ever required, every migration newer than
`deployed_release` in `db/rollback_safety.yml` has a working `down`
(`irreversible_migrations` in `db/rollback_safety.yml` is empty), and
`rails db:migrate VERSION=<deployed_schema_version>` returns the database to
exactly the old `db/schema.rb`. It must be run **after** the code rollback, never
while the new release is serving. What it destroys for good, and what it
cannot bring back, is pinned per migration in
`spec/migrations/rollback_roundtrip_spec.rb` ("loses, and only loses, ...");
read that example before running it. A dropped table (S2F-074: `trip_emails`)
comes back empty: its rows were deleted when it was dropped. Migrating up
again recreates the schema exactly;
`spec/migrations/rollback_roundtrip_spec.rb` pins both facts.

## Where each deploy-time step came from

So none is lost when this file is edited.

| Step | Source |
| --- | --- |
| Storage guard in the release phase, `SKIP_STORAGE_VERIFY` | `lib/tasks/storage.rake`, PR #122 |
| Self-cleaning constraint migrations, `rake db_integrity:preflight` (optional read-only count of what they will remove; exists only in the new release) | `lib/db_integrity/`, PR #141 |
| `INVALID` index check | PR #134 |
| Queue boot lines, `ACTIVE_JOB_QUEUE_ADAPTER`, `SOLID_QUEUE_IN_PUMA`, no separate worker process | `config/puma.rb`, `config/environments/production.rb`, PR #173 |
| `trips:backfill_creators` | `lib/tasks/trips.rake`, PR #201 |
| `trophies:reevaluate_private` | `lib/tasks/trophies.rake`, PR #180 |
| `founder:backfill` | `lib/tasks/founder.rake`, PR #145 |
| Throttle log pruning | `config/recurring.yml`, PR #125 |
| `ALLOWED_HOSTS` | `lib/allowed_hosts.rb`, PR #183 |
| `APP_HOST`, `SMTP_PASSWORD` (preferred name; the legacy `password` var still works, nothing to change) | `config/environments/production.rb`, PR #137 |
| HTTP to HTTPS redirect check | PR #184 |
| `/up` | PR #200 |
| Ruby version on the platform | PR #108 |
| Lockout columns stay on rollback | PR #191 |
| `SENTRY_TRACES_SAMPLE_RATE` (optional, default 0.1) | PR #112 |
| Smoke account password must be 8+ characters for `smoke_test:ensure_account` | PR #187 |
| Feature kill switches | `lib/feature_flag.rb`, PR #205 |
| Smoke suite and Sentry watch after a deploy | `.github/workflows/smoke.yml`, `.claude/agents/release-watcher.md`, `bin/release-watch` |
| Nightly `starter_feed:refresh_video_posts` on the platform scheduler (already set up, unchanged) | `docs/starter_feed.md` |

# Operations: is production healthy?

This app is deployed and run by agents. Nobody watches a dashboard, so every
health signal is something an agent can read from a terminal. This page lists
each signal, what an alarm on it means, and the first runbook step.

`<host>` is the production base URL (the `SMOKE_BASE_URL` secret; never write
it into the repo, a PR or a log).

Nothing listed here carries user data. Signals are status words, counts, job
class names and task names: no coordinates, emails, tokens, addresses or
message contents. Keep it that way when adding one.

## Where to look

| Signal | Read it with | Answers |
| --- | --- | --- |
| Uptime (Sentry) | Sentry issues of the uptime type ("Downtime detected for ..."), from the Sentry uptime monitor on `/up/ready` | Is the site up right now, and when was it down? Minute-level; a downtime is a Sentry issue, so the release watch and the triager see it. |
| Production monitor | `gh run list --workflow monitor.yml -L 7` | Once a day: dependencies, the live commit, certificate expiry, security headers and public pages. |
| Readiness endpoint | `curl -s https://<host>/up/ready` | Which dependency is unhealthy right now? |
| Revision endpoint | `curl -s https://<host>/up/revision` | Which commit is serving? |
| Post-deploy gate | `gh run list --workflow smoke.yml -L 5` | Did the last deploy pass? |
| Sentry issues | the `/triage` agent (GET-only API) or pasted issues | Errors, the alerts below, and the `operations-check` cron monitor. |
| Admin dashboard | `/admin` → "Background jobs" (admin sign-in) | Queue health and the unscreened-photo backlog, as numbers. |
| Admin AI usage | `/admin/ai_usage` → "Daily report" | Skipper usage against each cap, per day. |
| Logs | the platform's log stream, one JSON object per line | Everything else; filter with `jq`. |

## The readiness endpoint: `GET /up/ready`

`/up` only says the process is alive. `/up/ready` checks every dependency and
answers `200 {"status":"ok","checks":{...}}` or
`503 {"status":"degraded","failing":["name",...]}`. Each check is one word:
`ok`, `fail`, or `skipped` (not applicable in this environment, or the database
is down so it could not be asked). It needs no token and returns no data. The
answer is cached in the process for 10 seconds (storage for 60) and the route
is rate limited to 30 requests a minute per address, so it cannot be used to
load the database. Code: `lib/readiness.rb`, thresholds: `app/services/queue_health.rb`.

| Failing name | Meaning | First step |
| --- | --- | --- |
| `database` | `SELECT 1` failed or took over 3 seconds. | Check the database's status with the platform; every page is failing too. If a deploy just happened, roll back (deploy runbook section 6). |
| `migrations` | The schema is behind the code: a migration did not run. | The release phase failed or was skipped. Read the release log; fix forward or roll back. Never run migrations down by hand. |
| `cache_redis` | The cache Redis does not answer `PING`. | Rate limits and caches fail open (the site still works, burst throttles stop counting). Check the Redis add-on's status; `CacheErrorReporter` events in Sentry say when it began. |
| `cable_redis` | The Action Cable Redis does not answer. | Live updates (Turbo Streams broadcasts) are not delivered; pages still load. Same Redis as above unless configured apart. |
| `queue_supervisor` | A Solid Queue process (supervisor, worker, dispatcher or scheduler) is not registered, or its newest heartbeat is over 3 minutes old. | Jobs are not running: no photo moderation, no push, no recurring tasks. Check `SOLID_QUEUE_IN_PUMA` is not `0` and `ACTIVE_JOB_QUEUE_ADAPTER` is unset, then restart the web process. Jobs wait in the database and run after the restart. |
| `queue_backlog` | The oldest waiting job has waited over 5 minutes, or a job has been running over 15. | The worker is stuck or overwhelmed. Look at `/admin` for counts and at the log for the running job's class (`"job":"..."`). A restart releases a stuck worker; its job is retried. |
| `failed_jobs` | More than 10 failed jobs are stored. | Something fails repeatedly. `/admin` shows the classes. The Sentry events for those job classes (tag `job_class`) have the error. `FailedJobSweep` deletes them after a day, so the count falls by itself once the cause is fixed. |
| `recurring_tasks` | A recurring task is over 30 minutes late. | The scheduler is not enqueuing. The operations check normally re-runs a missed task within 10 minutes; if this still fails, the scheduler or the whole queue is down: see `queue_supervisor`. |
| `storage` | None of the 3 newest stored files (older than an hour) could be found in the storage service. | Photos are failing to load. Check the storage account's status and credentials; `rake storage:verify` is the full check (it writes, so it is not run per request). |

The gate (`bin/post-deploy-check`) asks `/up/ready` for up to 90 seconds after
a deploy (`POST_DEPLOY_READY_WAIT`), because the queue registers a moment after
Puma starts. Sentry's uptime monitor asks it every few minutes, and the
daily monitor workflow once a day.

## The production monitor: `.github/workflows/monitor.yml`

Runs `bin/production-monitor` once a day (it ran every 15 minutes until 2026-12-14, but GitHub dropped most of those runs; minute-level uptime is now the Sentry uptime monitor on `/up/ready`) with only the base URL secret,
and skips with a notice when that secret is not set. A failed attempt is
retried once after 60 seconds, so one dropped connection is not an alarm. A
red run is an alarm; the failing check names are in the log
(`gh run view <id> --log | grep -E 'PASS|FAIL'`).

| Check | Fails when | First step |
| --- | --- | --- |
| `ready` | `/up/ready` is not 200. The failing dependency names are printed. | The table above. |
| `revision` | `/up/revision` does not name a commit. | The app cannot say what is deployed: dyno metadata is off and the build recorded none. The owner enables it; until then a deploy cannot be verified. |
| `tls-certificate` | The certificate expires in under 14 days (or the handshake fails). | Managed certificates renew by themselves about a month ahead, so under 14 days means renewal is failing: check the platform's certificate status and DNS. 14 days leaves time for a human. |
| `hsts` | No `Strict-Transport-Security` header, or its max-age is zero. | `config.force_ssl` was lost or a proxy strips headers. Treat as a bad deploy. |
| `security-headers` | `X-Frame-Options`, `X-Content-Type-Options`, `Referrer-Policy` or `X-Permitted-Cross-Domain-Policies` is missing. | Same. |
| `csp` | No Content Security Policy header (enforced, or report-only while `CSP_REPORT_ONLY` is set). | Same. |
| `public:<n>` | A public address in `MONITOR_PUBLIC_URLS` (monitor.yml: the pages people type; `www` only for now, the bare domain is commented out there until its forwarding keeps the path) does not end in a 200 HTML page after redirects. | If the same page passes on the platform hostname, it is the domain, not the release: the bare domain is not a platform domain, so it relies on the registrar forwarding it to `www` with the path kept. Fix DNS or forwarding; do not roll back. |

Limits of this signal: GitHub may start a scheduled run late or skip one under
load, and disables schedules in a repository with no activity for 60 days. A
gap in the run history means "not measured", not "healthy". The Sentry cron
monitor below is the independent second opinion on the queue.

## Is Heroku set up the way we said? `bin/heroku-check`

`config/heroku.yml` says what production should look like: the web command, the
stack, certificates, required config vars, and what each dyno size and database
plan allows. `bin/heroku-check` reads the app through Heroku's API (GET only,
needs `HEROKU_API_KEY`; config values are never printed) and lists what differs.
Change the file first, watch the check fail, then change production.

`bin/heroku-check --dynos 2` asks whether it could run two web dynos and names
what has to change first (dyno size, database connections). Run it before
scaling. How much traffic one dyno's worth of app carries is the load test's
question: `ruby script/load_test.rb capacity`, `load-test.yml` nightly.

## Sentry alerts raised by the app

The operations check (`app/services/operations_check.rb`, every 10 minutes as
a recurring task) raises these. Each has a fixed fingerprint, so repeats join
one issue instead of opening a new one every 10 minutes. The last row is
raised by a job, not the operations check.

| Issue title | Level | Meaning | First step |
| --- | --- | --- | --- |
| `Background queue is unhealthy` | error (warning when the only problem is failed jobs) | `extra.problems` lists what: missing process, old heartbeat, job waiting over 5 minutes, job running over 15, failed jobs present, recurring task missed. `extra.failed_jobs_by_class` counts failed jobs per class. | As for the matching `/up/ready` name. Failed jobs are reported from the first one, while `/up/ready` only fails above 10. |
| `Recurring tasks missed their schedule and were run late` | warning | A recurring task's run was over 5 minutes late (the process was down or restarting at the time) and has now been run. `extra.tasks` names them. | None if it is rare: restarts cause it. Repeated for the same task: the scheduler is unhealthy. |
| `Photos could not be screened by moderation` | warning | Moderation failed 3 sweeps in a row for some photos, which stay visible and unscreened. | Look at the `ModeratePhotoJob` errors in Sentry. A photo over the image-size limit of the moderation service fails every time: it needs a human look in the admin area. |
| `Skipper usage has reached 80% of the global daily cap` | warning, once per UTC day | 800 of the 1,000 prompts allowed in any 24 hours are used. At 1,000 Skipper refuses everyone until usage falls. | Open `/admin/ai_usage`. Organic growth: tell the owner (raising a cap is the owner's decision, never an agent's). One address or a few accounts: abuse; the per-user and per-address caps and Turnstile should have held, so find out why they did not. |
| `Dropped N failed background job(s) left unhandled for over a day` | error | `FailedJobSweep` deleted failed jobs nobody handled. | Find why those job classes failed (Sentry tag `job_class`). |
| Any error with `extra.unscrubbed_photo_blob_id` (from `ScrubPhotoLocationJob`; threshold: any) | error | An upload's GPS scrub failed and five background re-scrubs failed too: that stored photo may still carry the place it was taken (spot privacy). The photo is still shown. | Repair that blob from a Rails console: `StoredPhotoLocationScrub.scrub_blob(ActiveStorage::Blob.find(<blob id>), repair: true)` (`rake photos:scrub_locations` cannot repair it: it cleans up the checksum and variants only when it rewrites the file, and a blob whose clean-up failed after the rewrite reads as already clean). Then run `rake photos:scrub_locations` for the general case (it retries every stored photo and prints any that fail), and investigate the error class: the same class failing every time points at a `PhotoLocationScrubber` bug, which needs a fix card. |

**Cron monitor `operations-check`.** Every run of the operations check sends a
check-in (`ok` or `error`) and tells Sentry to expect one every 10 minutes. A
missed check-in means the check did not run at all: the queue, the scheduler or
the whole process is down. This is the alarm that still fires when the app is
too broken to report anything itself. It appears under Sentry's cron monitors
once the first check-in arrives; alert routing for it is configured in Sentry
by the owner.

The operations check also runs any recurring task whose run was missed, so a
restart at the wrong minute does not skip a day's pruning or report.

## Every Sentry event

Each event carries `release` (the commit, from `AppRevision`), `environment`,
and the tags `request_id` (inside a request), `job_class` and `queue` (inside
a job). `lib/sentry_context.rb` adds these around the scrubbing hooks in
`config/initializers/sentry.rb`. It also removes job arguments and replaces
every literal in SQL text (breadcrumbs and query spans), because the "near me"
search writes the angler's position into its SQL.

No event carries the page the visitor came from: the hooks remove the
`Referer` header, and a redirect breadcrumb has its status but not its target
(which can be that page). We do not store that address (S2F-168).

A shared catch link is filtered too: what follows `/c/` in an address, and the
link's token by its own shape (its dashes plain or as `%2D`), are sent as
`[Filtered]`. That covers the request URL and headers, the transaction name,
messages, exception messages, breadcrumbs, spans, and the string values of tags
and extra, nested ones included (S2F-175, S2F-177). It does not cover hash keys,
symbols or other objects (a `URI`, say) in tags and extra, so don't put an
address there.

To go from an alert to the log lines of the request that raised it: take the
event's `request_id` tag and filter the logs for it.

## Logs

Production logs are one JSON object per line (`lib/structured_log.rb`):

```json
{"time":"...","level":"INFO","env":"production","revision":"a3f1c9e07b2d","request_id":"...","event":"request","method":"GET","path":"/fishing-spots","route":"public_spots#index","format":"html","status":200,"duration_ms":41.3,"db_ms":6.2,"view_ms":28.9,"user":"u_5f2a91c0b7de"}
```

- One `"event":"request"` line per request. Useful filters: `status >= 500`,
  `duration_ms > 1000`, one `request_id`, one `route`.
- No parameters, no query string, no client address. Secret path segments
  (signed file ids, tokens) are `[FILTERED]`.
- A shared catch link is filtered from the text of every JSON line's values,
  request line or not: what follows `/c/` in an address, and the link's token by
  its own shape (its dashes plain or as `%2D`), are `[FILTERED]`
  (`lib/share_link_filter.rb`, shared with Sentry). Hash keys and symbols are not
  filtered. The text joined to the token goes too, such as `/photo` or a closing
  quote.
- Puma's own error lines are not JSON and not filtered: a malformed request, or
  an error that escapes the app, can still put a token in one.
- `user` is a keyed hash of the member's id: the same member always has the
  same value, and it cannot be turned back into an id without the app secret.
- A request the sign-in check turned away is logged as `401`, as Rails does,
  although the browser is then redirected to the sign-in page.
- Lines written inside a job carry `job` and `job_id`. Job arguments are never
  logged (`ApplicationJob.log_arguments = false`).
- Other lines are `{"message": "..."}` with the same fields. Prefixes worth
  knowing: `[readiness]`, `[operations]`, `[skipper-report]`, `[jobs]`.
- `LOG_FORMAT=plain` (config var, no deploy) goes back to Rails' plain lines.
  Plain lines can carry share tokens, signed file ids and client addresses, so
  use it only as long as needed.
- Never set `RAILS_LOG_LEVEL=debug` in production: debug logging prints the SQL
  of every query, values included.

### The router log has every share link

Heroku itself writes the router line, with the full path of each request, so the
app can't filter it: `heroku logs` has the token of every visit to a shared
catch. This repository does not record whether a log drain exists. Before
`catch_share_link` goes past admins, someone with Heroku access checks:

1. `heroku drains -a <app>`: is any drain listed? Its address can hold a
   password, so never paste the output.
2. `heroku addons -a <app>`: is any logging add-on listed?
3. If either is: who can read it, and how long does it keep lines?
4. Who has access to the Heroku app, and so to `heroku logs`?

The answers go to Scott with the question whether members get
`catch_share_link`. S2F-177 being released does not answer them. Agents do not run
these commands.

## Photo moderation backlog

Every uploaded photo gets a row in `photo_screenings` when `ModeratePhotoJob`
reaches a verdict (`safe`, `flagged`) or gives up (`failed`). A photo with no
row was never screened: its job was lost, or it was uploaded before
screening existed or before the upload-ordering fix.

`PhotoModerationSweep` (hourly) re-queues the job for unscreened photos,
newest first, a few per run. `/admin` shows how many are waiting and how many
were given up on. Cost and limits: `docs/azure_cost_controls.md`.

## Skipper cost guard

`SkipperDailyReport` keeps one row per UTC day: prompts (signed-in and guest),
how many members and guest addresses used their whole allowance, how many
answers failed (Azure errors and timeouts), the busiest 24 hours seen, and
whether the 80% alert fired. `/admin/ai_usage` shows the last 30 days; the
same line is logged daily with the prefix `[skipper-report]`. Rows are kept
400 days. The caps themselves live in `AiController` and are not changed by
any of this.

## Errors that are caught on purpose

Every `rescue` in jobs and services either reports the error or is listed here
with the reason it does not.

| Where | What happens to the error |
| --- | --- |
| `ApplicationJob` (every job) | Reported to Sentry, job dropped after retries. |
| `ModeratePhotoJob` | Reported; the photo is marked `failed` and picked up by the sweep. |
| `UploadedImage.scrub_location` (upload-time GPS scrub) | Reported; the upload goes ahead and `ScrubPhotoLocationJob` re-scrubs the stored file after commit. |
| `ScrubPhotoLocationJob` | Retried 5 times, then reported once with `extra.unscrubbed_photo_blob_id`; a file already gone is dropped silently. |
| `DiscardPhotoVariantsJob` (delayed variant discard after a re-scrub) | Retried 3 times, then reported and dropped by `ApplicationJob` (`dropped_job: DiscardPhotoVariantsJob`; the log line `[uploads] Variant re-discard gave up: blob=<id>` names the blob): a variant of that photo may still carry the location; `rake photos:scrub_locations` does not rebuild variants, so destroy that blob's variant records by hand (`StoredPhotoLocationScrub.discard_variants(blob_id)`). |
| `SendPushNotificationJob` | Reported. |
| `AiController` answer failures | Reported as a warning (tag `source: skipper`) and counted in the daily report; the angler sees a fallback line. |
| `TurnstileVerifier` | Reported as a warning (tag `source: turnstile`); verification fails closed for that request. |
| `CacheErrorReporter` | Reported, at most once a minute per process. |
| `config/initializers/solid_queue.rb` | Reported through `Rails.error`, which reaches Sentry. |
| `GeocodeSpotJob` | Ignored on purpose: the error text can quote the spot's coordinates, and the spot works without a city. Logged as the error class only. |
| `UnfurlLinkJob` | Ignored on purpose: a dead or slow link is normal, and the error can quote the link. |
| report and avatar notifications (record gone) | Ignored on purpose: the work is already done or no longer needed. |
| Announcement broadcasts | Ignored on purpose: run from a console by a person, and the error text carries addresses. |
| `AzureService`, `ContentModerationService` response parsing | Re-raised as a typed error, which the caller above reports. |
| `PublicSpotSearch` parameter parsing | Ignored on purpose: bad input from a visitor, answered as "no filter". |
| `StorageVerifier`, `AzureHealthcheck`, `AppRevision`, `DbIntegrity` | Deploy tooling: the failure is the command's exit status and output. |
| `SkipperDailyReport.record_answer_error`, `RequestLogContext`, the log formatter | Ignored on purpose: bookkeeping must never break the request it describes. |

## Thresholds, and why

| Threshold | Value | Why |
| --- | --- | --- |
| Heartbeat age | 3 minutes | Solid Queue beats every minute and prunes a process after 5. Three missed beats is a real stall, and it is noticed before the prune. |
| Oldest waiting job | 5 minutes | Jobs normally start within a second. Five minutes is far outside normal and still short enough that a stuck photo-moderation job matters. |
| Longest running job | 15 minutes | Every job is a few network calls with timeouts; none is expected to run for minutes. |
| Failed jobs (`/up/ready`) | more than 10 | One failed job should not fail a deploy gate or page anyone; the Sentry alert already reports from the first. Ten means something is failing repeatedly. |
| Recurring task late: re-run | 5 minutes | Longer than a restart, shorter than the 10-minute check interval. |
| Recurring task late: `/up/ready` fails | 30 minutes | Three operations checks had the chance to re-run it and did not. |
| TLS certificate | 14 days | Renewal is automatic well before this; two weeks is time for a person to fix DNS. |
| Skipper alert | 80% of the global daily cap | Leaves a fifth of the day's allowance to react before anglers are refused. |
| Readiness cache | 10 seconds (storage 60) | A flood of requests costs one set of queries every 10 seconds. |
| Uptime interval | Sentry uptime monitor, a few minutes (its own setting) | GitHub's 15-minute schedule was dropped most of the time (4 runs in 3.5 days to 2026-12-14); Sentry checks on time and opens an issue on downtime. The `monitor.yml` workflow runs daily for what Sentry does not check (certificate, headers, public pages). |

## What is still invisible

- Nothing pages a person. A red monitor run and a Sentry alert wait until an
  agent or the owner looks; routing Sentry alerts to a phone is the owner's
  setup in Sentry.
- Uptime is measured by Sentry's uptime monitor at its interval: an outage
  shorter than that is not seen. Certificate and header drift is seen within
  a day (the daily `monitor.yml` run) or at the next deploy's gate.
- Memory, CPU, dyno restarts and router errors (timeouts, connection limits)
  are only in the platform's own metrics and log lines.
- Database size, connection count and slow queries beyond a request's `db_ms`.
- Whether an email was delivered (the mail provider's side).
- Whether a push notification reached a phone (APNs accepts or rejects; the
  rest is Apple's).
- Azure's own spend: the app counts prompts and failures, not money. The
  budget and its alerts are set in Azure (`docs/azure_cost_controls.md`).
- A photo larger than the moderation service accepts can never be screened:
  it shows up as "given up on" and needs a human.
- Browser-side errors: JavaScript failures in the web app and crashes in the
  iOS shell are not reported anywhere.

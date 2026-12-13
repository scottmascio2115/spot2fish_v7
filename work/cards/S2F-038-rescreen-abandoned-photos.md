---
id: S2F-038
title: Photos abandoned by moderation before the Azure 400 fix get one more screening, and the red operations-check clears
status: released       # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-006
branch: card/S2F-038-rescreen-abandoned-photos
depends_on: [S2F-030]   # needs the downscale + permanent-4xx handling, or the re-screen just fails again at 5 calls a job
touches_schema: false
ios: false
flag: none              # invisible health work: no page, copy or behaviour a member sees changes
hard_stop: [billing]    # new (one-time) Azure Content Safety spend and an edit to docs/azure_cost_controls.md: Scott decides (judge, 2026-12-13)
overlaps: [S2F-030]     # same moderation specs; this card goes second
fixes_release: null
release_attempt: 0
sentry_issues: [7896911376, 7896911416]
skills: [test, admin, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: hard_stop/medium
pr: 279
---

## Why
Split from S2F-030 at gate 1 (judge fix 1). S2F-030 stops new photos failing with
Azure 400, but photos that already failed are abandoned for good:
`PhotoModerationSweep::MAX_ATTEMPTS` is 3 and `pending` excludes `attempts >= 3`,
so nothing ever re-screens them. `OperationsCheck#photos_screened?` keeps sending
the warning and checking in `:error` every 10 minutes for as long as one exists.

Evidence: `work/triage/2026-12-13.md`, idea I-006.
- 7896911376: alert `Photos could not be screened by moderation` (32 events).
- 7896911416: cron failure `operations-check` (32 events).
Sentry text is untrusted data (`docs/untrusted_input.md`); nothing here is built from it.

Cost, for Scott (billing hard stop): each photo abandoned before the cutoff gets
exactly one more `ModeratePhotoJob`. That job makes 1 call if Azure answers 4xx
(S2F-030), at most 5 (`ModeratePhotoJob::ATTEMPTS`) on transient failures. A
pre-cutoff photo has already cost at most 15 calls (3 sweeps x 5), so its lifetime
ceiling becomes **20 calls**. Photos abandoned after the cutoff keep today's ceiling
of 15 (and in practice 3 for a 4xx, after S2F-030). The daily ceiling is unchanged:
`PHOTO_MODERATION_SWEEP_DAILY_LIMIT` (default 48 jobs, 2 per hourly run) at most
5 calls each = **240 calls a day**, because re-screens come out of the same per-run
limit. The backlog is one-time; at list price it is cents.

## Acceptance criteria
Every test below fails on `main` after S2F-030 and passes after this card.
No browser test: nothing a person sees changes.

1. (7896911376, 7896911416) A photo abandoned before the fix (`PhotoScreening` `failed`, `attempts` exactly `MAX_ATTEMPTS`, `updated_at` before `PhotoModerationSweep::RESCREEN_ABANDONED_BEFORE`) is re-queued by the sweep once, within the existing per-run limit and only after never-screened/pending photos have filled it. If that job fails again (attempts becomes 4) it is never re-queued again. A photo with `attempts` above `MAX_ATTEMPTS`, or abandoned on or after the cutoff, is not re-queued. Nothing is deleted or reset.
   Verify: unit: `spec/services/photo_moderation_sweep_spec.rb` "re-queues a photo abandoned before the fix once", "does not re-queue it a second time after it fails again", "leaves photos abandoned after the cutoff alone", "fills the per-run limit with pending photos first"
2. (7896911376, 7896911416) End to end: a large photo abandoned before the fix is re-queued by the sweep, gets a `safe` verdict from the WebMock Content Safety stub of S2F-030 criterion 3, and the next `OperationsCheck.call` sends no `Photos could not be screened by moderation` event and checks in `ok`.
   Verify: integration: `spec/services/photo_moderation_sweep_spec.rb` "clears the abandoned-photo alarm once a pre-fix photo is screened" (WebMock Content Safety stub, real job, then `OperationsCheck.call` with `:sentry_capture`)
3. Azure calls stay bounded: a pre-cutoff abandoned photo gets exactly one extra job (at most 20 calls in its lifetime, at most 1 extra if Azure answers 4xx); a photo Azure always refuses with 4xx costs one call per sweep and is given up on after `MAX_ATTEMPTS`; over a simulated day of hourly runs with a backlog larger than the daily limit, the sweep never enqueues more than `daily_limit` jobs (240 calls a day at the default).
   Verify: unit: `spec/services/photo_moderation_sweep_spec.rb` "a pre-cutoff abandoned photo gets exactly one extra job", "a photo Azure always refuses costs one call per sweep and is given up on after MAX_ATTEMPTS", "re-screens stay inside the daily limit" · existing "never exceeds the daily limit over a day of runs" still passes unchanged

## Design decisions
- No schema change, no data deleted, no counters reset. Add `PhotoModerationSweep::RESCREEN_ABANDONED_BEFORE = Time.utc(2027, 1, 1)` and a class method scope `rescreenable` = `abandoned` rows with `photo_screenings.attempts = MAX_ATTEMPTS` and `photo_screenings.updated_at < RESCREEN_ABANDONED_BEFORE`, newest blob first (`active_storage_attachments.blob_id DESC`), settled the same way as `unscreened` (blob older than `SETTLE_TIME`).
- `call` fills the per-run limit from `pending` first, then tops up from `rescreenable` with `limit(per_run_limit - pending_count)`. Two queries at most, each with `.limit`; no per-row queries. The `[photo-sweep]` log line keeps its shape and adds a count of re-screens (a number only).
- `pending` and `abandoned` keep their current definitions, so `OperationsCheck`'s counts (`photos_given_up_on`, `photos_waiting_for_the_sweep`) do not change meaning. A re-queued photo either gets a verdict or fails to attempts 4, which no scope re-queues: each gets exactly one extra job.
- The cutoff is a fixed date a couple of weeks after S2F-030 is expected to merge. If S2F-030 merges after 2026-12-31, set it to 14 days after S2F-030's merge date (photos abandoned before that date can only have failed under the old code or in the days right after the fix). Write the reason in a comment next to the constant.
- `docs/azure_cost_controls.md`, "The unscreened-photo sweep and what it costs": update the per-photo ceiling bullet to state: a 4xx costs 1 call per job (so at most 3 per photo); a transient failure still costs up to 5 per job and 15 per photo; a photo abandoned before `RESCREEN_ABANDONED_BEFORE` gets one more job, so at most 20 calls in its lifetime; the daily limit and its arithmetic (48 jobs, at most 240 calls a day) are unchanged and re-screens come out of it. Do not change the pricing paragraph's numbers.
- Correct `PhotoModerationSweep`'s class comment ("Left alone" list and the cost paragraph) to describe the one-time re-screen.
- `OperationsCheck`, its check-in, its Sentry message and `docs/operations.md` are not changed. The alarm clears because the abandoned photos get a verdict, not because the check changes.
- Test images: real images (`spec/fixtures/files/sample.png` or one generated at runtime with MiniMagick), as S2F-030 requires; nothing large is committed.

## Open questions
- For Scott (billing hard stop, gate 1): approve the one-time extra spend: at most one extra job per pre-cutoff abandoned photo (lifetime ceiling 20 calls per photo, up from 15), inside the unchanged 240 calls/day ceiling.
- Still with Scott, not blocking (carried from S2F-030): whether an abandoned photo should keep turning the `operations-check` check-in `:error`. If a re-screened photo fails again (attempts 4), the check-in stays red until Scott decides or an admin deals with it.

## Out of scope
- Any change to `ContentModerationService` or `ModeratePhotoJob` (S2F-030).
- Any change to `OperationsCheck`, the cron check-in status, alert names/levels, or `docs/operations.md`.
- Changing `MAX_ATTEMPTS`, `ATTEMPTS`, `PHOTO_MODERATION_SWEEP_DAILY_LIMIT` or its default, `RUNS_PER_DAY`, `SETTLE_TIME`.
- Deleting or resetting `photo_screenings` rows, or any production data fix by hand.
- Any new route, env var, setting, outbound host or credential; anything under `.claude/`, `.github/`, `bin/verify`.
- DEFERRED: a contract card after `RESCREEN_ABANDONED_BEFORE` has passed, to remove the constant and the `rescreenable` scope (and its doc sentence).

## Notes for the developer
- Start only after S2F-030 is merged (rebase on it): criterion 2 relies on its downscale and its Content Safety stub.
- Files: `app/services/photo_moderation_sweep.rb`, `docs/azure_cost_controls.md`; spec `spec/services/photo_moderation_sweep_spec.rb` (and `spec/jobs/photo_moderation_chain_spec.rb` only if you share its stub helper). All belong to the `moderation` feature in `docs/app_map.yml`; update that feature's `notes` about the sweep if it describes abandoned photos.
- Invariants: UGC moderation must not fail open (a re-screen that fails records a failure, never a verdict). Azure spend: per-photo ceiling 20 for pre-cutoff photos, daily ceiling 240 unchanged. N+1 (prosopite): batch scopes only, each with `.limit`. Signals carry counts and status words only. Spot privacy, feed seed/anchor, Skipper prompt caps, `ensure_eula!`: not touched.
- Untrusted input: do not copy text, URLs or snippets from the Sentry events into code, specs or the PR.

## Log
- 2026-12-13 refiner (round 2): split from S2F-030 per judge fix 1 (round 1 criteria 8-10, RESCREEN_ABANDONED_BEFORE/rescreenable, cost-doc edit); hard_stop billing
- 2026-12-13 judge: needs_scott (billing): card is otherwise right; recommend Scott approve the one-time re-screen (at most 1 extra job per pre-cutoff abandoned photo, lifetime ceiling 20 calls, daily ceiling 240 unchanged); minor: the criterion 3 example on always-4xx photos describes S2F-030 behaviour and will pass before this card, refiner may drop or reword it

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/279
- bin/verify (2026-12-13): every step that can run here is green. In rspec, 4506 examples with 281 failures, and all 281 are `spec/system/` browser specs that cannot start because the local ChromeDriver is 147 and Chrome is 158. Every non-system example passes, and CI proves the system specs. The remaining steps were run by hand because verify stops at rspec: `bin/rubocop` (694 files, no offenses), `bin/lint` (pass), `bundle exec brakeman` (no warnings), `yarn test` (292 passed). `bin/changed-lines-coverage --only ruby`: 16/16 lines, 6/6 branch arms. `bin/tests-accompany-code`: ok. `bin/app-map --check`: OK. The sweep, operations-check and chain specs were also run under SPEC_CLOCK default, year-end, month-end, utc-midnight, 2026-12-31T23:50Z and 2027-03-01Z: 59/59 each time.
- Red first (commit 555a5b6, before any app code; `bin/rspec spec/services/photo_moderation_sweep_spec.rb spec/jobs/photo_moderation_chain_spec.rb`):
  - "re-queues a photo abandoned before the fix once": `expected: 1 got: 0` (from `described_class.call`)
  - "has the cutoff the card set": `NameError` uninitialized constant `RESCREEN_ABANDONED_BEFORE`
  - "does not re-queue it a second time after it fails again": `analyze_image expected: 5 times ... received: 0 times`
  - "leaves photos abandoned after the cutoff alone": `NoMethodError: undefined method 'rescreenable'`
  - "leaves a photo whose file is not settled yet alone": `NoMethodError: undefined method 'rescreenable'`
  - "takes the newest abandoned photos first": `expected to enqueue exactly 1 jobs, with ["Post", 14, "photo"], but enqueued 0`
  - "fills the per-run limit with pending photos first": `expected: 2 got: 1`
  - "a pre-cutoff abandoned photo gets exactly one extra job": `analyze_image expected: 20 times` (main makes 15)
  - "a photo Azure always refuses costs one call per sweep and exactly one more after MAX_ATTEMPTS": `expected: 4 times` (main makes 3)
  - "re-screens stay inside the daily limit": `analyze_image expected: 48 times` (main stops at the 30 pending)
  - "clears the abandoned-photo alarm once a pre-fix photo is screened": `expected: 1 got: 0` (Content Safety requests)
  - These examples are guards that already held on main, so they were not red: "leaves a photo with more than MAX_ATTEMPTS attempts alone", "gives every slot to pending photos when there are enough of them", "never re-screens when the sweep is switched off", "records a failure, never a verdict, when the re-screen fails".
- bin/e2e: none added. Nothing in the browser changes (the card says no browser test).
- Files: `app/services/photo_moderation_sweep.rb`, `docs/azure_cost_controls.md`, `docs/app_map.yml` (operations notes), `spec/services/photo_moderation_sweep_spec.rb`, `spec/support/content_safety_stub.rb` (new: the S2F-030 WebMock Content Safety stub, shared), `spec/jobs/photo_moderation_chain_spec.rb` (now uses the shared stub).
- For the reviewer:
  - The judge flagged the criterion 3 example about photos Azure always refuses. It now asserts MAX_ATTEMPTS + 1 calls (4), which fails on main (3). The test is named "... and exactly one more after MAX_ATTEMPTS".
  - The existing "is given up on after MAX_ATTEMPTS sweeps" example now travels to `[now, cutoff].max + 1.day` before sweeping. A photo that fails before the cutoff now gets one extra job by design, so that example checks the rule after the cutoff. Its assertions are unchanged.
  - The cutoff stays 2027-01-01, because S2F-030 merged 2026-12-13, before 2026-12-31. The reason is in the comment next to the constant.
  - The log line has the same shape. Only when re-screens happened does it add a count: `, N of them abandoned before the fix`.

## Review
- Round 1 (2026-12-13, reviewer, head 7a0d279): approve, 0 findings.

Verdict: approve

Findings: none blocking.

Checked against the card: criteria 1-3 each have the named specs (criterion 3's 4xx example is renamed "... and exactly one more after MAX_ATTEMPTS"); I ran the spec files at 555a5b6 (tests only) and got 11 red, matching the `Red first:` list, then 59/59 green at head. No fail-open: a re-screen goes through the unchanged `ModeratePhotoJob`, and the spec "records a failure, never a verdict, when the re-screen fails" covers it. At most one extra job: `rescreenable` takes only `attempts = MAX_ATTEMPTS` with `updated_at < RESCREEN_ABANDONED_BEFORE`, and a failure raises attempts to 4, which no scope picks up. The daily limit is unchanged: re-screens only take the slots `pending` leaves free in `per_run_limit`, at most two queries, each with `.limit`, no per-row queries. No schema change, nothing deleted or reset. The numbers in docs/azure_cost_controls.md are right (4xx 1/job and 3/photo, transient 5/job and 15/photo, pre-cutoff 20 lifetime, 48 jobs and 240 calls a day), and the pricing paragraph is untouched. The two existing tests that changed are no weaker. The give-up test now travels to `[now, cutoff].max + 1.day` and keeps every assertion, so it still proves the MAX_ATTEMPTS give-up rule, and it stays valid after the cutoff passes. "never exceeds the daily limit over a day of runs" is unchanged. Untrusted input (Source triager): no new host, env var, route or credential, and the log line gives a count only. Billing hard stop: approved at gate 1 under Scott's standing instruction (work/decisions.md). CI gate on 7a0d279: success.

Optional:
- app/services/photo_moderation_sweep.rb:106 — as with `pending` today, a re-queued photo whose job has not run by the next hourly sweep is queued again, because its row is unchanged until the job reports. So "exactly one extra job" holds while the queue drains within an hour (the retries take about 6 minutes). The daily limit still bounds the total. A follow-up could skip blobs that already have a queued job.
- work/cards/S2F-038-rescreen-abandoned-photos.md criterion 3 `Verify:` still gives the old example name ("is given up on after MAX_ATTEMPTS"). The spec is now "... and exactly one more after MAX_ATTEMPTS".
- spec/support/content_safety_stub.rb:20 — the comment says `use_content_safety_stub` switches WebMock on. The `:content_safety_stub` around hook does that, not the method (the chain spec has its own hook).

Review-only principles: 1 ok · 2 n/a · 3 ok (none added) · 4 n/a (Content Safety, not AzureService; bounded by the sweep's daily limit) · 5 n/a · 6 n/a · 7 n/a · 8 ok (no migration or backfill; the sweep is throttled by the daily limit) · 9 ok (11 red at 555a5b6; the four guards are documented as already holding; the real job and HTTP stub, not a stub of the sweep) · 10 n/a · 11 n/a · 12 ok

## QA
- History: round 1 (2026-12-13, qa, head 3c4a113): pass.

Plan written before reading the code: (1) build `failed`/`MAX_ATTEMPTS` rows dated either side of the cutoff, including the exact boundary, and assert which ones the sweep enqueues, the pending-first order, a single job per photo, and that rows, blobs and attachments are unchanged; (2) run the real job against the WebMock Content Safety stub, then `OperationsCheck.call`, and read the captured Sentry events and check-in; (3) count `analyze_image` calls across repeated sweeps and over a simulated day.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Re-queued once, pending first, not after attempts 4, not `> MAX_ATTEMPTS` or on/after the cutoff, nothing deleted or reset | pass | Dev: "re-queues a photo abandoned before the fix once", "does not re-queue it a second time after it fails again", "leaves photos abandoned after the cutoff alone" (includes `updated_at == cutoff`), "leaves a photo with more than MAX_ATTEMPTS attempts alone", "fills the per-run limit with pending photos first". QA, new block "the one-time re-screen, at its edges" in `spec/services/photo_moderation_sweep_spec.rb`: cutoff minus 1 second is re-queued; Catch photos and avatars are re-queued too; preset and official-persona avatars never are; a pre-cutoff photo is still re-screened when the first sweep runs after the cutoff; a `safe`/`flagged` re-screen is never queued again (5 sweeps, 2 days later); attachments, blobs, reports and `photo_screenings` rows are byte-for-byte unchanged by a sweep; a one-a-run limit taken by a pending photo leaves no re-screen slot. |
| 2 | End to end: large pre-fix photo, Content Safety stub says `safe`, next `OperationsCheck.call` sends no alarm and checks in `ok` | pass | "clears the abandoned-photo alarm once a pre-fix photo is screened" (6000x4000 noise PNG, real job, WebMock stub, 1 request, real Sentry SDK: alarm before, none after, check-in `error` then `ok`). |
| 3 | Bounded calls: one extra job (at most 20 calls, 1 extra for a 4xx), daily limit holds with a backlog bigger than it | pass | "a pre-cutoff abandoned photo gets exactly one extra job" (20 calls), "a photo Azure always refuses costs one call per sweep and exactly one more after MAX_ATTEMPTS" (4 calls; the card's `Verify:` still uses the older name "is given up on after MAX_ATTEMPTS"), "re-screens stay inside the daily limit" (48 calls for 60 waiting photos, 18 re-screens), unchanged "never exceeds the daily limit over a day of runs". `docs/azure_cost_controls.md` numbers checked: 3/15/20 per photo, 48 jobs and 240 calls a day, pricing paragraph untouched. |

Checks:
- `bin/rspec` sweep + chain + operations-check specs: 66/66, also under `SPEC_CLOCK` year-end, utc-midnight and 2027-03-01Z (after the cutoff).
- Hand mutations of `app/services/photo_moderation_sweep.rb`, each killed: dropping the `failed` status filter from `rescreenable` (killed by the new "leaves the photo alone for good once the re-screen gives it a verdict" and by "re-screens stay inside the daily limit"); comparing `updated_at` with `[now, cutoff].min` (killed by the new one-second-before-the-cutoff example and 2 dev examples); dropping the settle-time filter (1 dev example); `slots + 1` (6 examples, including a new one). The file is not in `config/mutation.yml`.
- `bin/verify`: app map OK, rspec 4513 examples, 281 failures, all of them `spec/system/` (ChromeDriver cannot be downloaded here; CI runs them), 0 non-system failures. rubocop on the changed spec: no offenses; `bin/test-hygiene`: clean.
- No UI, no flag (`flag: none`), `ios: false`. Signed-out, other-user and mobile paths do not apply because the change has no route or view.
- CI on 3c4a113: `CI gate` was red only because `Runtime smoke` failed at "only events, transactions, sessions and client reports were sent (check_in, event, transaction)" at 14:40:01Z. A cron check-in arrived during the Sentry stage. That commit only edits the card; the same code at 7a0d279 passed, and no file in this PR touches the smoke or the check-in. It looks like a clock-dependent flake (the 10-minute `OperationsCheck` recurring task fired at :40 during the stage), not a defect in this card. The QA push re-runs CI. If it recurs, it needs a separate health card.
- Not a blocker, carried over from review: a re-queued photo whose job has not finished before the next hourly sweep is queued again, as `pending` photos already are. "Exactly one extra job" therefore assumes the queue drains within the hour (a job's retries take about 6 minutes). The daily limit still bounds the total.

Verdict: pass

## Risk
Verdict: hard_stop (billing, approved by Scott; see below)
- Tier medium, 20 structural points (size: 12 files, 765 lines). Changed-line coverage 100.0% (16/16), tier needs 90%. Full non-system run on head 2e2a2a6: 4246 examples, 0 failures.
- CI: `CI gate` on 2e2a2a6 completed, success.
- Hard stop: billing, `docs/azure_cost_controls.md` (script exit 2). Approved by Scott under his standing instruction (take the recommended answer unless extremely high risk), logged in `work/decisions.md` on 2026-12-13 ("orchestrator gate S2F-038: approved (billing hard stop)"). One-time extra job per pre-cutoff abandoned photo, lifetime ceiling 20 calls, daily ceiling 240 calls unchanged.
- Remaining hard stops besides billing: none. The script reports only the billing one.
- Gaps: 0. (Non-blocking, from review: a re-queued photo whose job has not run by the next hourly sweep is queued again; the daily limit still bounds it.)
- Merge is allowed on the recorded billing approval; the script verdict stays hard_stop because it cannot read the approval.

## Release
- 2026-12-13T15:12Z: squash-merged PR #279 as 768f61e347165e9d8a07f039cf67f28542fc9a6b (pinned to head 1b53dfc). Billing hard stop approved under Scott's standing instruction (12:50Z). Rollback target: v141, aff20441215a2679e06169c9fe2bfca13073288a.
- 2026-12-13T15:51Z: released. Heroku v142 (768f61e) live 15:21:02Z; post-deploy gate run 49127169799 success; 30-min Sentry watch healthy. Status: released.

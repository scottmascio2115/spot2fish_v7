---
id: S2F-168
title: Signing up with Do Not Track or Global Privacy Control on records no signup word, and our error monitor never gets the previous page's address
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-021
branch: card/S2F-168-no-previous-page-or-signup-word-against-the-signal
depends_on: [S2F-163]
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: []            # no shared code; must be live before or together with S2F-165 (PR 418)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/high
pr: 425
---

## Why
Scott approved this policy wording on 2026-12-22 (S2F-165, final text 2): "We do not store the
address of the page you came from, and we do not record this word when your browser sends a Do Not
Track or Global Privacy Control signal." The wording is fixed and the code does not match it yet.
The refiner reproduced three gaps in a throwaway spec on 2026-12-22:

1. `SignupRef` checks the signal only when the word arrives. A visit to `/?ref=catch_share` without
   it, then a sign-up with `DNT: 1` or `Sec-GPC: 1`, stored `catch_share`.
2. Sentry events keep the `Referer` header without its query string. An error sent
   `https://other.example/some/private/page`. Traced requests (10% by default) send it too.
3. New: sentry-rails records each redirect's `location` as a breadcrumb, and `redirect_back_or_to`
   (follow, like, recast, report) redirects to the previous page. Following an angler from
   `/discover?lat=..&lng=..` sent that address, with only the values of `lat` and `lng` filtered.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. A visitor who arrives with `ref=catch_share` and no signal, then sends the sign-up form with `DNT: 1` or `Sec-GPC: 1`, gets an account with no `signup_source`. The sign-up works as before.
   Verify: integration: `spec/requests/signup_source_spec.rb` "stores nothing when the sign-up itself sends Do Not Track or Global Privacy Control" (one sign-up per header) · e2e: `e2e/journeys.spec.ts` "new angler: ..." (existing, stays green)
2. Once a request that reads or sets the word carries either signal, a word remembered earlier is forgotten. A sign-up refused with errors while the signal is on, then sent again without it, stores nothing, and so does a visit to `/` with the signal between arrival and sign-up. With no signal, or with `DNT: 0` and `Sec-GPC: 0`, the word is recorded as today.
   Verify: integration: `spec/requests/signup_source_spec.rb` "forgets the word after a refused attempt with the signal on", "forgets the word when a later visit sends the signal", "records the ref when the privacy headers are present but off" (existing; add the headers to its sign-up) · unit: `spec/controllers/concerns/signup_ref_spec.rb` "forgets a remembered word on a request with DNT: 1", and the same for `Sec-GPC`
3. A Sentry error event for a request that came from another page has no `Referer` header, and that page's address appears nowhere in what is sent. The other headers are unchanged.
   Verify: integration: `spec/sentry/request_reporting_spec.rb` "sends no Referer", "sends only this fixed set of request headers" (existing, without `Referer`) · unit: `spec/initializers/sentry_spec.rb` "removes the Referer and returns the event itself" · CI: `Runtime smoke` (the `sentry` stage) under `CI gate`
4. A traced request that sends the angler back to the page they came from (following an angler from a page with a query string) sends no `Referer` and no address of that page anywhere in the transaction. The redirect breadcrumb keeps its status only.
   Verify: integration: `spec/sentry/request_reporting_spec.rb` "keeps the previous page's address out of a transaction that redirects back" · unit: `spec/initializers/sentry_spec.rb` "keeps the redirect target out of redirect breadcrumbs"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- One card, not two: each fix is a few lines, both make the same two approved sentences true, and S2F-165 needs both.
- `SignupRef` gets one private predicate for the signal (`DNT` or `Sec-GPC` equal to `'1'`, the test it has today). When it is true, `remember_signup_ref` and `signup_ref` both delete `session[:signup_ref]` and return nil. `take_signup_ref` goes through `signup_ref`. The check stays in the helper so that S2F-160's page and I-075 get it; `RegistrationsController` needs no change.
- `config/initializers/sentry.rb`: the hook deletes the `Referer` header instead of trimming it. Remove `:location` from the `redirect_to.action_controller` breadcrumb items, the way `:path` is removed from the controller items, and keep `:status`. This drops every redirect target, not only the ones that go back: a breadcrumb cannot tell them apart. Keep the rest of the hook, including `strip_query` for span paths.
- Update the initializer's header comment, which says the Referer is sent.
- `script/runtime_smoke/sentry_stage.rb` checks today that the Referer equals `https://example.test/discover`, so CI goes red without an edit. Change that check to "no Referer header", keep its "no user is attached" half, and loosen nothing else.
- No flag: nothing changes on screen, and a flag that starts off would leave the policy untrue. No edit to `docs/feature_flags.yml`.
- No migration and no backfill: an account does not record whether the signal was on, so old rows cannot be told apart.
- The policy wording is not changed here.
- Judge: `flag: none` is an accepted exception to the flag guardrail: nothing changes on screen, and a flag that starts off would keep the leak.
- Judge: `script/runtime_smoke/sentry_stage.rb` is a check CI runs, so its edit may only tighten it: "no Referer header" in place of the trimmed one, "no user is attached" kept, and the request still sends a Referer so the check can fail. Any other change to that file, or any `gate_integrity` path in the diff, comes back to the judge.
- Judge: the branches of S2F-140 (`config/initializers/sentry.rb`, `spec/initializers/sentry_spec.rb`) and S2F-184 (`sentry_stage.rb`, `spec/sentry/request_reporting_spec.rb`) edit the same files, in other lines. Treat both as overlaps: whichever merges second catches up and keeps both changes.

## Out of scope
- Google Analytics and Plausible (open note 1).
- Events already stored in Sentry (open note 2).
- The policy text and its specs (S2F-165).
- `BlogController#countable_view?`, which has the same header test and is already correct.

## Open notes
Neither stops this card. Note 1 bears on whether S2F-165's first sentence is true.

1. For Scott: Google Analytics is live. On 2026-12-22 the public home page (`www.spot2fish.com`) loaded `gtag.js` with a measurement ID; Plausible was not on it (the layout loads one or the other).
   - The code: `layouts/_analytics.html.erb` loads the script without checking Do Not Track or Global Privacy Control. By default Google Analytics collects the referring page's address and sets cookies.
   - The policy today: "We honor Do Not Track signals and do not track, plant cookies, or use advertising when a Do Not Track (DNT) browser mechanism is in place", and "We do not allow third-party behavioral tracking". It does not name Google Analytics or Plausible among the service providers.
   - To check: in the Google Analytics property, whether the page referrer is collected and for how long it is kept. Then decide whether "We do not store the address of the page you came from" may go live while that runs. Stopping the script for either signal, or for everyone, would be its own card (`hard_stop: [product]`); so would naming Google Analytics in the policy.
2. For Scott: events Sentry stored before this ships keep their `Referer` until Sentry's retention period removes them. To check: that period, under the Sentry plan.

## Notes for the developer
- Files: `app/controllers/concerns/signup_ref.rb`, `config/initializers/sentry.rb`, `script/runtime_smoke/sentry_stage.rb`, the four spec files above, `docs/app_map.yml` (the `signup_source` note under `accounts`), `docs/operations.md` ("Every Sentry event": no previous page, no redirect target).
- Replace the two existing examples that expect a trimmed Referer: "drops the Referer query string and returns the event itself" and "drops the query string from the Referer".
- In the Sentry specs, give the previous page a path that appears nowhere else and assert that `everything_sent` does not include it. Criterion 4 needs `sentry_traces: 1.0` and a same-host Referer, since other hosts fall back to the default page.
- Checked, nothing to change:
  - Production's JSON request log carries no referrer, and `StructuredLog` detaches Rails' "Redirected to ..." line. `LOG_FORMAT=plain`, the emergency switch, would bring that line back; whether production sets it was not checked.
  - No column in `db/schema.rb` is for a referrer. `throttle_logs.path` is the request's own path, and `blog_page_views` keeps the page read and a daily one-way code.
- Never log the referrer or the word. `users.signup_source` still comes only from the session.
- `docs/app_map.yml` is also edited on the S2F-160, 161, 162, 164 and 167 branches, in other entries.
- Release order: before PR 418 (S2F-165) or together with it, never after.

## Log
- 2026-12-22 refiner: created from the two mismatches in S2F-165's `## Dev`; both reproduced, and a third (the redirect breadcrumb) found and added
- 2026-12-22 judge: approve (gate 1 round 1): 4 observable criteria with Verify paths, one PR, no migration, no hard stop. Read in the code: `signup_ref` does not check the signal, the Sentry hook only trims the Referer, and sentry-rails 7.3.0 records `location` for redirects. Three design lines added; no tests run by the judge. This approves the code fixes only: it does not settle open notes 1 and 2, or whether S2F-165 may go live
- 2026-12-22 developer: PR 425 opened at bb5b8628, all 4 criteria implemented; quick checks and the smoke `sentry` stage pass locally, `CI gate` still running
- 2026-12-22 reviewer: changes (round 1) at bb5b8628: the code passes review; the one finding is a red `CI gate` (the Playwright job hit its 15-minute limit after a slow package download). Re-run it and the gate, no code change
- 2026-12-22 qa: pass (round 1) on bb5b8628: all 4 criteria, with specs, 16 browser sign-ups and a local Sentry listener; no tests added; CI gate still red and needs its re-run
- 2026-12-22 conflict-resolver: PR 425 head `bb5b8628` merged as `3ec1b3d1` into `card/S2F-168-171-172-164-batch` (head `0733542f`, on PR 434's `6f0b77eb`), no conflicts, no lines lost; quick checks and journeys pass, system specs left to CI; original branch untouched
- 2026-12-23 reviewer: approve in batch A (PR 437, head `aee1f63f`), 0 findings; this card's lines unchanged; `CI gate` green on that head
- 2026-12-23 qa: batch A pass at `aee1f63f` (PR 437): sign-up word and admin count agree with the signal on and off
- 2026-12-23 conflict-resolver: batch A (PR 437) caught up with main `a290526f` (PR 438): head `a46a1e43`, no conflicts, no lines of ours changed; quick checks and journeys pass, trips included; catch-up not clean (`config/initializers/sentry.rb`, `spec/initializers/sentry_spec.rb`, `e2e/journeys.spec.ts`)
- 2026-12-23 reviewer: approve batch A's catch-up (PR 437, head `a46a1e43`, main `a290526f`), 0 findings; this card's lines unchanged; `CI gate` green on that head
- 2026-12-23 qa: batch A pass (round 2) at `a46a1e43` (PR 437, caught up with PR 438): sign-up word, admin count and Sentry (after PR 438 changed its initializer) re-checked
- 2026-12-23 risk-scorer: batch A (PR 437, head `a46a1e43`, main `a290526f`): auto_merge/high, changed lines 49/49, 0 gaps, no hard stop, `CI gate` success
- 2026-12-23 conflict-resolver: main `0ff5c11a` merged as `a60aa1db` and pushed, no conflicts, our lines unchanged; quick checks, sign-up and privacy signal journeys pass; catch-up not clean (`sentry.rb`, its spec and `docs/operations.md` changed on both sides)
- 2026-12-23 reviewer: approve (round 3) PR 425 on its own at `a60aa1db`, main `0ff5c11a`: 0 findings, our lines unchanged; `CI gate` green on that head
- 2026-12-23 qa: pass (round 3) at `a60aa1db` (PR 425 alone, main `0ff5c11a`): all 4 criteria; 34 browser sign-ups, and a local Sentry stand-in with main as the control
- 2026-12-23 risk-scorer: `a60aa1db` (PR 425 alone, main `0ff5c11a`): auto_merge/high, changed lines 7/7, 0 gaps, no hard stop, `CI gate` success
- 2026-12-23 releaser: **not merged**. Every check passed on `a60aa1db`, but the Claude Code auto mode classifier denied the merge command ("Destructive or Unwanted Actions"); tried once, no other route. PR 425 left open
- 2026-12-23 conflict-resolver: round 2: main `a428f581` (S2F-200) merged as `306234d7` and pushed, no conflicts, our lines unchanged; catch-up clean; quick checks, sign-up and privacy signal journeys pass
- 2026-12-23 reviewer: diff identity same at `306234d7` (PR 425, main `a428f581`), approve kept; `CI gate` green on that head
- 2026-12-23 risk-scorer: `306234d7` (PR 425, main `a428f581`): auto_merge/high, changed lines 7/7, 0 gaps, no hard stop, `CI gate` success
- 2026-12-23 conflict-resolver: round 3: main `c956b125` (S2F-204) merged as `f0942fd6` and pushed, no conflicts, our lines unchanged; catch-up clean; quick checks, sign-up and privacy signal journeys pass
- 2026-12-23 reviewer: diff identity same at `f0942fd6` (PR 425, main `c956b125`), approve kept; `CI gate` still running on that head
- 2026-12-23 risk-scorer: `f0942fd6` (PR 425, main `c956b125`): auto_merge/high, changed lines 7/7, 0 gaps, no hard stop, `CI gate` success
- 2026-12-23 release-watcher: **released** as v286 (13:45:47Z, `85343cba`); post-deploy gate success (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51347501309), Sentry watch healthy to 14:17:48Z. **Not confirmed**: that Sentry still receives error events or traces from this release, or that live events carry no Referer (see Release)

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/425 (head `bb5b8628`, base `95300df5`)

Checks on 2026-12-22, all passing: `bin/verify --fast` (2471 examples, 0 failures, 63 pending), `bin/lint`, brakeman (0 warnings), `bin/tests-accompany-code`, `bin/changed-lines-coverage --only ruby` (7/7 lines, 4/4 branch arms), the four changed spec files under `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day, and `ruby script/runtime_smoke.rb sentry` (own database and Redis).
`CI gate`: still running at hand-off, not waited for. The full suite was not run. `gitleaks` is not installed here, so no local secret scan.

Red first:
- `bin/rspec spec/requests/signup_source_spec.rb`, "stores nothing when the sign-up itself sends ...": `DNT: 1 stored the word`
- same file, "forgets the word after a refused attempt with the signal on": `DNT: 1 left the word behind`
- same file, "forgets the word when a later visit sends the signal": `DNT: 1 on root_path kept the word`
- `bin/rspec spec/controllers/concerns/signup_ref_spec.rb`, "forgets a remembered word on a request with DNT: 1", and Sec-GPC: `expected false got true` (`session.key?(:signup_ref)`)
- `bin/rspec spec/initializers/sentry_spec.rb`, "removes the Referer and returns the event itself": got `"Referer" => "https://www.example.com/discover"`
- same file, "keeps the redirect target out of redirect breadcrumbs": `expected: [:status] got: [:status, :location]`
- `bin/rspec spec/sentry/request_reporting_spec.rb`, "sends no Referer": `has_key?("Referer") to be falsey, got true`
- same file, "sends only this fixed set of request headers": `the extra elements were: ["Referer"]`
- same file, "keeps the previous page's address out of a transaction that redirects back": 3 failures, the first `has_key?("Referer") to be falsey, got true`
- `ruby script/runtime_smoke.rb sentry`: `FAILED: there is no Referer header and no user is attached`
- Green from the start, as guards: "records the ref when the privacy headers are present but off" and "keeps a remembered word on a request with DNT: 0", and Sec-GPC.

e2e: no new spec. The existing "new angler" journey passes on desktop and mobile, using the installed Chromium build 1243 where Playwright expects 1255.

Files: `app/controllers/concerns/signup_ref.rb`, `config/initializers/sentry.rb`, `script/runtime_smoke/sentry_stage.rb`, `docs/app_map.yml`, `docs/operations.md`, and the four spec files the card names.

For the reviewer:
- `bin/risk-score`: auto_merge, tier high, 41 points, no hard stop, so no `gate_integrity` path. `sentry_stage.rb` changes only the one check the judge allowed.
- Overlap: PR 396 and PR 422 edit the same Sentry files and `docs/app_map.yml`. `git merge-tree` of each with this head had no conflicts.
- An under-age refusal returns before the word is read, so that POST does not clear it. The redirect to `/` does, if the browser sends the signal there too. `RegistrationsController` is unchanged, as the card says.
- Open notes 1 (Google Analytics) and 2 (events already in Sentry) are untouched and still for Scott.

## Review
Verdict: approve (round 3, 2026-12-23, PR 425 on its own, head `a60aa1db`; see "Alone, caught up with main" below). Kept at heads `306234d7` and `f0942fd6` after clean catch-ups.

History: round 2, approve in batch A (PR 437) at `aee1f63f` and again at `a46a1e43`.

History: round 1, `changes` on 2026-12-22 at head `bb5b8628`, base `95300df5`, only for a red `CI gate`. Its text follows.

The code has no blocking finding. The verdict is `changes` only because `CI gate` is red on this head.

1. `.github/workflows/ci.yml:369` (`Playwright e2e`, 15-minute limit; no line of this diff): `CI gate` failed on `bb5b8628` because this job was cancelled at its time limit. "Install Playwright OS dependencies" took 7 min 7 s (22.7 MB at 54 kB/s; 8 to 19 s in the recent runs compared). 215 of 217 tests had passed, none was reported failed, and 2 had not finished; "new angler" passed on desktop and mobile. Every other job the gate counted passed, `Runtime smoke` included. Done looks like: the job re-run, then the gate re-run, `CI gate` green on `bb5b8628`. If the head does not change, the code needs no second review.

What was checked:
- The four changed spec files in a scratch copy with its own database: 83 examples, 0 failures. With the old `signup_ref.rb` and `sentry.rb`, 10 fail, covering all four criteria. Six single mutations each fail at least two examples: no check in `signup_ref`; either method returning without forgetting; no `Sec-GPC`; Referer kept; `location` kept.
- `script/runtime_smoke/sentry_stage.rb:210`: tightened only, as the judge asked. The request still sends a Referer (line 159), "no user is attached" is kept, nothing else in the file changed.
- Under-age refusal (`registrations_controller.rb:27`): not a finding. That POST neither reads nor sets the word and creates no account. Probed with each header: the word is still in the session after the POST and gone after the redirect to `/`; a sign-up sent straight after it with the signal stores nothing.
- Policy sentence 2: true of `users.signup_source`, whose only writer is `RegistrationsController#build_resource` through `signup_ref`.
- Policy sentence 1, in our code: like, recast and report with a same-host, other-host and malformed Referer, fully traced, left nothing of the previous page in what Sentry was sent. No column, app JavaScript or JSON log line holds a referrer. sentry-rails' structured logging is off, and Devise's one use of the referrer needs `:timeoutable`, which `User` does not have.

For Scott, before S2F-165 goes live (read in the code, not tested in production; none blocks this card):
- Open note 1 also bears on sentence 2. By default Google Analytics sends the page's full address, so a visit to `/?ref=catch_share` would give it the word too, signal or not.
- The hosting router's own request log normally includes the query string, so it may hold `ref=catch_share`. To check: whether those logs are kept or forwarded.
- `LOG_FORMAT=plain` would bring back "Redirected to ..." lines, which can be the previous page. To check: that production does not set it.

Optional:
- `docs/app_map.yml:77`: "A request to any of the three" is slightly too wide, since an under-age POST does not forget the word.

Review-only principles: 1 ok, 2 n/a, 3 n/a (no disabled check in the diff), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok (the `DNT: 0` / `Sec-GPC: 0` examples pass on the old code too; they guard existing behaviour), 10 n/a, 11 n/a, 12 ok

### Batch A (2026-12-23)
Verdict: approve, 0 findings. PR 437, head `aee1f63f0997bd8b3d34c0ad05751850f585324c`, base `27ad1470`. `CI gate` is green on that exact head.
- This card's added and removed lines are the same in the batch as on `bb5b8628`, and every merge is exactly what git produces by itself.
- Own run in a scratch copy: the batch's changed specs (system specs left to CI) plus the caching, analytics, blog, feed and logbook specs, 980 examples, 0 failures.
- The signal test exists twice: `SignupRef#signup_ref_refused?` and `PrivacySignal#privacy_signal?` (S2F-170). They cannot disagree today: same two headers, same comparison, same request; 121 pairs of header values gave the same answer. `/` is not publicly cached, so no stored copy skips the check.
- Optional, after release: make `signup_ref_refused?` call `privacy_signal?`, the clean-up S2F-170's card already plans, so a later change to one cannot miss the other. The comment in `signup_ref.rb` ("same test as BlogController") goes with it.
- Round 1's only finding, the red `CI gate`, is settled by the green gate on the batch head.

### Batch A catch-up (2026-12-23)
Verdict: approve, 0 findings. PR 437, head `a46a1e437d29a0fedd8daa28717efb287cad6673`, caught up with main `a290526f` (PR 438). `CI gate` is green on that exact head.
- Diff identity: same added and removed lines in every file; old `27ad1470..aee1f63f`, new `a290526f..a46a1e43`. `bin/catch-up-check` says not clean only because main also edited `config/initializers/sentry.rb`, `spec/initializers/sentry_spec.rb` and `e2e/journeys.spec.ts`, so those were read for meaning. Both merges are exactly what git produces by itself.
- Own run in a scratch copy, in four parallel parts with a database each: 1,938 examples, 0 failures (system specs and the browser journeys left to CI).
- `sentry.rb`: PR 438 only changes how the share of traced requests is read; a mistyped value now traces 10%, where it used to trace none. The hook that removes the previous page still runs on errors and traced requests alike, and the redirect target is still dropped. With main's `sentry.rb` put back, 5 of the Sentry examples fail. The Sentry gems did not change.

### Alone, caught up with main (2026-12-23)
Verdict: approve, 0 findings. PR 425, head `a60aa1db16002c4a2f682ac04cc9b2e04f5139a1`, main `0ff5c11afec389cd91448462351b8692e28a04f9`. `CI gate` is green on that exact head (06:40:31Z).
- Diff identity: same added and removed lines in all 9 files; old `95300df524f95b09df3c9d2c93a631eac96033b9..bb5b8628512a6f16a17e3e88337348d9302a3c83`, new `0ff5c11a..a60aa1db`. The merge is exactly what git produces by itself. `bin/catch-up-check` says not clean only because main also edited `config/initializers/sentry.rb`, its spec and `docs/operations.md`.
- `sentry.rb` and its spec: the same files, byte for byte, as approved in batch A at `a46a1e43`. The only overlap is S2F-140's trace rate parsing; PR 400 and S2F-172 touch neither file.
- PR 400 (photo re-scrub) reports to Sentry from a job, with a blob id only; nothing there needs the previous page. Its rows in `docs/operations.md` and this card's paragraph are both kept.
- S2F-172's "Dismiss" is a new action that redirects back. Probed with every request traced: nothing of the previous page is sent.
- Own run in a scratch copy, two parallel parts with a database each: 312 examples, 0 failures (Sentry, sign-up, privacy signal, photo re-scrub and share re-check specs), plus the probe. System specs and browser journeys left to CI.

### Second catch-up, diff identity (2026-12-23)
Diff identity: same. Earlier verdict (approve) kept, 0 findings.
- Old `0ff5c11afec389cd91448462351b8692e28a04f9..a60aa1db16002c4a2f682ac04cc9b2e04f5139a1`, new `a428f581ff10d94a1732c5f203a20c28b4373772..306234d7dcbfb4f82f0ecd2fb5a0a0881a36a189` (PR 425).
- `bin/catch-up-check`: clean. The whole diff is identical apart from `index` lines, all 9 files, and the merge is exactly what git produces by itself.
- New on main is only S2F-200 (PR 444). Of this card's files it changes only `docs/app_map.yml`, in other entries, and its app code adds nothing about Sentry, redirects, the session or the privacy headers.
- `CI gate` is green on `306234d7` (11:02:02Z). No specs run by the reviewer this time.

### Third catch-up, diff identity (2026-12-23)
Diff identity: same. Earlier verdict (approve) kept, 0 findings.
- Old `a428f581ff10d94a1732c5f203a20c28b4373772..306234d7dcbfb4f82f0ecd2fb5a0a0881a36a189`, new `c956b1258473bdf54125d442b7134049f6603584..f0942fd67989f65ebe2fa1490f0c36f7457b0e9a` (PR 425).
- `bin/catch-up-check`: clean. The whole diff is identical apart from `index` lines, all 9 files, and the merge is exactly what git produces by itself.
- New on main is only S2F-204 (PR 445), an admin count. Of this card's files it changes only `docs/app_map.yml`, in other entries.
- `CI gate` was still running on `f0942fd6` when this was written, with no failed check so far: it must be green on that head before release. No specs run by the reviewer.

## QA
Verdict: pass

Round 3, 2026-12-23, PR 425 alone, head `a60aa1db16002c4a2f682ac04cc9b2e04f5139a1`, caught up with main `0ff5c11a`. `CI gate` and `Runtime smoke` are success on this head.
History: round 1 pass at bb5b8628; batch A (PR 437) pass at aee1f63f and a46a1e43.

| # | Result | Evidence |
| --- | --- | --- |
| 1 | pass | Named spec passes. In the browser, arriving with the word and no signal, then sending the form with `DNT: 1` or `Sec-GPC: 1`: account made, no word stored. "new angler" journey passes, desktop and phone |
| 2 | pass | Named specs pass. In the browser, for each header, no word stored when the signal came on arrival only, on a visit to `/` in between, throughout, or on a refused attempt that was then resent without it. `catch_share` stored with no signal (from `/` and `/users/sign_up`), with `DNT: 0`, after a plain visit in between, and when refused then resent with no signal. Nothing stored with no ref or an unknown one |
| 3 | pass | Named specs pass. Running app reporting to a local stand-in for Sentry: a 500 reached from another site's page sent no `Referer` and nothing of that address |
| 4 | pass | Named specs pass. Follow, like and S2F-172's "Dismiss", each sent from `/discover?lat=..&lng=..` and redirected back there: no `Referer`, nothing of that page, and the redirect breadcrumbs hold only the status |

**Control:** the same Sentry walk on main `0ff5c11a` sent the `Referer`, the other site's address and the redirect target, so the check can fail.

**Ran:** the four changed spec files, 85 examples, 0 failures, also at `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day; Sentry, initializer, privacy signal, analytics and registration specs, 168 examples, 0 failures; `bin/e2e` sign-up journeys and privacy signal tests, 11 passed, setup included (Chromium 1259); 17 browser sign-ups per screen size, 34 in all. The Sentry walk traced every request.

**Not run or tested:** `bin/verify --fast` and `bin/spec-for` (the conflict-resolver ran the first on this head); the smoke `sentry` stage here (CI ran it); recast and report by hand; `Sec-GPC: 0` in a browser (a spec covers it); a browser's own privacy setting (the tests set the headers); the real Sentry service; production. Open notes 1 and 2 are still for Scott.

No tests added, nothing pushed.

## Risk
Round 4, 2026-12-23, this card alone (PR 425), head `f0942fd67989f65ebe2fa1490f0c36f7457b0e9a`, base `origin/main` `c956b1258473bdf54125d442b7134049f6603584`.
History: round 1 (batch A, PR 437, `a46a1e43`): auto_merge/high, 49/49 for the four cards, no stops; rounds 2 and 3 (`a60aa1db`, `306234d7`): auto_merge/high, 7/7, `CI gate` success.

Verdict: auto_merge

- Tier high, 41 structural points: auth 20 (`concerns/signup_ref.rb`), config 15 (`config/initializers/sentry.rb`), size 6. 9 files, 173 lines.
- Changed-line coverage 100% (7/7), tier needs 95%. Branch arms 4/4.
- Gaps: none. Hard stops: none. No raise: app, config and script diff read; added and removed lines are the same as at `306234d7`.
- No migration, no flag: live for everyone on release.
- CI on the head: `CI gate` success (completed 13:41:20Z, read 13:41Z), no failed check.
- Local run: a subset (`signup_ref`, Sentry initializer and request reporting, `signup_source`, `registrations`, `blog`): 170 examples, 0 failures. The whole suite and the runtime smoke are CI's.
- Release order: live before or together with PR 418 (S2F-165).

## Conflicts
Verdict: resolved (2026-12-23, main `c956b125` merged into the branch as `f0942fd6`)

History: round 1, main `0ff5c11a` merged as `a60aa1db`, catch-up not clean (`config/initializers/sentry.rb`, its spec and `docs/operations.md` changed on both sides, in different places). Round 2, main `a428f581` (S2F-200) as `306234d7`, clean. Round 3, this one: S2F-204 (PR 445). No conflicts in any round.

No hand edits. This card's added and removed lines are the same before and after in all 9 files. The only file both sides changed is `docs/app_map.yml`, both sides' entries kept.

Meaning: S2F-204 wanted admins to see how many catches were sent late each week. It changes the admin metrics and dashboard only, nothing this card uses.

Checks on `f0942fd6`: before the push, this card's specs (134 examples, 0 failures) and `bin/app-map --check`. After it, `bin/verify --fast` pass (2,641 examples, 0 failures, 63 pending; 13 JS tests); `bin/lint` pass; `bin/e2e` sign-up journeys and privacy signal tests: 12 passed, setup included, on the local Chromium 1243. Not run: `script/runtime_smoke.rb sentry` (CI runs it). `CI gate` on this head not read.

Catch-up: clean
Old base `a428f581ff10d94a1732c5f203a20c28b4373772`, old head `306234d7dcbfb4f82f0ecd2fb5a0a0881a36a189`, new main `c956b1258473bdf54125d442b7134049f6603584`, new head `f0942fd67989f65ebe2fa1490f0c36f7457b0e9a` (`bin/catch-up-check`, exit 0; registry `docs/app_map.yml` changed on both sides: allowed).

## Release
- 2026-12-23 before the merge: live is Heroku v283 (a config release), commit `0ff5c11afec389cd91448462351b8692e28a04f9`; this is the rollback target.
- Not merged: auto mode denied the merge command. Nothing was released.
- 2026-12-23 merged: PR 425, `85343cba8ccdabea311d01f12b9dcda074ef90b0`, 13:42:05Z. This supersedes "Not merged" above, and the rollback target is now v285, commit `c956b1258473bdf54125d442b7134049f6603584`.
- Heroku: v286, created **2026-12-23T13:45:47Z**. No migration, no flag: live for everyone.
- Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51347501309 (curl checks 26 of 26; Playwright 72 passed, including "a new angler signs up, confirms, signs in to the feed, and is removed again").
- Sentry watch: healthy, no regression reasons, to 14:17:48Z. Foreground windows with the same `--since`: 8 min (5 checks, ended 13:54:56Z), 8 min (5, 14:03:18Z), 8 min (5, 14:11:34Z), 4 min (3, 14:15:37Z), 1 min (2, 14:17:48Z).
- Sentry receipt: the `operations-check` cron check-ins are ok at 13:50, 14:00 and 14:10Z, so production still reaches Sentry. The project shows 0 error events received in the last 24 hours, before and after this release; the newest error event listed is 2026-12-17T17:21:34Z. So the healthy watch had no new events to judge.
- Traces: **not checked**. The session's Sentry token gets 403 on the organization queries that list transactions and ingest outcomes.
- Referer: **not checked on a live event** (there was none to read). The specs and the `Runtime smoke` sentry stage passed for this merge.
- Live, read-only: `/up/ready` ok, `/up/revision` is this commit, `/users/sign_up` 200.
- To close the gap: in Sentry, look for transactions with `release:85343cba8ccdabea311d01f12b9dcda074ef90b0` and check that their request headers have no Referer.
- Undone: nothing.
- Status: released.

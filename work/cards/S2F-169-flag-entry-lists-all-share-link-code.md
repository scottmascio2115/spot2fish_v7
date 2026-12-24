---
id: S2F-169
title: The shared-catch flag's reviewers are pointed at all of its main code
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-021
branch: card/S2F-169-flag-entry-lists-all-share-link-code
depends_on: [S2F-162]
touches_schema: false
ios: false
flag: none              # edits the registry entry of catch_share_link; adds no flag and moves none
hard_stop: [gate_integrity]
overlaps: [S2F-155]     # PR 424 adds one line to the trip_forecast entry of the same file
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: []
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
`catch_share_link` is a `privacy` flag, and the reviewers who decide whether it may move read
the files in its `code` list. S2F-162 moved the flag check and the rules about who may share
into a new file and added two more; none of the three is listed (S2F-162 review, optional 1).

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. In `docs/feature_flags.yml`, the `code` list of `catch_share_link` also has `app/services/catch_share/rules.rb`, `app/controllers/concerns/catch_cards.rb` and `app/javascript/controllers/share_controller.js`, and each path matches a file.
   Verify: unit: `spec/agent_loop/flag_registry_spec.rb` "gives every flag a known class, a summary and code paths that exist" (existing) · QA: load the file and read the entry's `code` list
2. The PR adds those three lines and changes nothing else: no other field, entry or file (this card's own records in `work/` aside).
   Verify: QA: `git diff --numstat origin/main...HEAD` shows `3  0  docs/feature_flags.yml` and no other file outside `work/`

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Judge (2026-12-22, in S2F-162): exactly these three lines, in a card of their own.
- No new spec, so nothing fails first: the existing spec proves the paths exist, and a new example would edit a second gate file.
- Append the lines at the end of the entry's `code` list, in the order above. `summary`, `class` and `metric` stay.
- Needs Scott's own yes on this diff. His approval of 2026-12-21 was for the entry as S2F-160 adds it and does not cover this.
- Order: after PR 415 has merged to `main` (the registry spec refuses paths that do not exist) and before `catch_share_link` leaves `off`. It does not hold up PR 415.

**Open question for the judge or Scott:** should the list also name the files of S2F-167 that keep a shared catch out of posts (`app/models/post.rb`, `app/jobs/unfurl_link_job.rb`, `app/views/posts/_link.html.erb`)? They run whatever the flag's stage, and the ruling names three lines only, so the card leaves them out. Answer before Scott's yes: a later addition needs another one.

## Out of scope
- Moving the flag, and any change to the code it names.
- Other files of the feature that are not listed. None reads the flag: `config/routes.rb`, `config/initializers/rack_attack.rb`, `app/views/layouts/_turbo_meta.html.erb`, the two stylesheets, `app/controllers/posts_controller.rb`, `app/views/posts/_post.html.erb`, `app/services/personal_bests/change.rb`, `app/controllers/concerns/signup_ref.rb`, and the admin panel of S2F-164.

## Notes for the developer
- File: `docs/feature_flags.yml` only. Checked on PR 415's head `87d30426`: all three paths exist, and `rules.rb` is the only file that reads the flag.
- PR 424 edits another entry of the same file; the lines do not touch.
- Invariants: none apply, no app code changes.

## Log
- 2026-12-22 refiner: created from the judge's ruling in S2F-162
- 2026-12-24 developer: folded into PR 440 (batch B, commit `a7aedb57`) as asked by the orchestrator: the three lines plus `app/controllers/concerns/catch_form_from_phone.rb`; no PR of its own. Scott merges PR 440 by hand
- 2026-12-24 release-watcher: **not released**. `CI gate` on `main` (`dd84b2cd`) failed at about 15:40Z only because iOS UI got no macOS runner (two attempts). Production stays on v300 (`1b987bb3`). Fix idea I-152; needs Scott to re-run iOS UI, then `CI gate`
- 2026-12-24 release-watcher: **released** as v302 (21:51:59Z, `a2e98804`, with PRs 455 and 446); post-deploy gate success (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51673443433), Sentry watch healthy to 22:23:36Z (weak evidence: no error event since 12-17). Flag `catch_share_link` left off

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Release
- Merged: PR 440 (with PRs 408, 412, 413, 415; S2F-169 folded in), `dd84b2cd1e20642aa09921b2caafa152d1e3be59`, 2026-12-24T15:08:58Z, 20 seconds after PR 455 (`f390ae8c`).
- **Failed, never deployed.** Heroku at 15:40Z: still v300, commit `1b987bb3cc8cda39734710af5d2a2e19151c9dcf`; no release time.
- `CI gate` on `main`: failure, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51611577506. The one failed job is `XCUITest (app + dev server)` (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51611577587), "not acquired by Runner of type hosted", attempt 2. iOS UI had passed on the PR head `c6ecf496`; every other workflow on `dd84b2cd` passed.
- Post-deploy gate, Sentry watch and live checks: not run (nothing new is live). Flag `catch_share_link` not touched (off). No migration.
- Undone: nothing. `main` holds code production does not run: release freeze.
- Fix idea: I-152 (release attempt 1). Status: needs_scott.
- **Released**, superseding "never deployed", the freeze and needs_scott above.
  - Heroku: v302, commit `a2e98804c0bee2e1d055304b4944cdc014bd84ba`, created **2026-12-24T21:51:59Z**. It contains `dd84b2cd` (PR 440), PR 455 and PR 446 (S2F-201). Rollback target: v301, commit `1b987bb3cc8cda39734710af5d2a2e19151c9dcf`. No file under `db/` changed: no migration.
  - `dd84b2cd` itself could not deploy: the 17:20Z scheduled smoke run left a red check on it (I-174), after the iOS runner failure.
  - Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51673443433 (curl checks 26 of 26; Playwright 76 passed).
  - Sentry watch: healthy, no regression reasons, to 22:23:36Z. Foreground windows with the same `--since`: 8 min (5 checks, ended 22:01:01Z), 8 min (5, 22:09:19Z), 8 min (5, 22:17:32Z), 6 min (4, 22:23:36Z). No issue seen and no error event since 21:10:15Z. The project shows 0 error events in 24 hours (newest 2026-12-17), so the quiet proves little. `operations-check` check-ins ok every 10 minutes to 22:20Z.
  - Live, read-only: a made-up `/c/<random>` and its `/photo` answer 404 with `X-Robots-Tag: noindex, noarchive`; blog index and a post load with `application` and `blog` stylesheets; landing and sign-up 200; `/up/ready` ok. A real shared link was not tried (flag off).
  - Flags `catch_share_link` and `offline_catch_queue`: not touched. Undone: nothing.
  - Status: released.

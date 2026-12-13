---
id: S2F-034
title: The previous holder's iPhone gets a "Your record was beaten" push that opens the Trophy Case
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-009             # the work/ideas.md entry this came from
branch: card/S2F-034-trophy-beaten-push
depends_on: [S2F-032, S2F-033]  # S2F-032: the job and cap; S2F-033: the trophy_beaten type and the job's opt-out order
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # Rails side only: PushNotifier already exists and the shell already opens relative push URLs
flag: trophy_beaten_notice  # same flag as S2F-032; unset/off in production sends nothing
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-032, S2F-033]  # app/jobs/trophy_beaten_notice_job.rb
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
---

## Why
I-009 asks for email and push. Anglers with the iOS app see a push sooner than an email. `PushNotifier.notify`
already fans out to a member's registered devices and is a no-op for members without one, so this is the job's
second delivery channel, inside the same daily cap.

## Acceptance criteria

1. When `TrophyBeatenNoticeJob` delivers to A (24-inch walleye length record beaten by a 26-inch walleye),
   `PushNotifier.notify` is called once for A with title "Your record was beaten", body
   "A 26-inch walleye now holds your Longest Walleye trophy." and url "/trophies".
   Verify: `spec/jobs/trophy_beaten_notice_job_spec.rb` "pushes the previous holder with the record and a Trophy Case link"
2. A member with `trophy_beaten` in `email_opt_outs` gets no push; a member with `email_enrolled: false` and no
   `trophy_beaten` opt-out still gets the push (and no email).
   Verify: `spec/jobs/trophy_beaten_notice_job_spec.rb` "the trophy_beaten opt-out stops the push" and "the global email opt-out does not stop the push"
3. Email and push share one daily cap: within 24 hours of a delivered notice, a second beaten record sends neither
   email nor push.
   Verify: `spec/jobs/trophy_beaten_notice_job_spec.rb` "one cap covers email and push"
4. The push text names no angler and no spot, city, state or coordinates.
   Verify: `spec/jobs/trophy_beaten_notice_job_spec.rb` "push text carries no angler name and no location"

## Design decisions

- Call `PushNotifier.notify(recipient, title:, body:, url: '/trophies')` from the job's `deliver` step after the
  email, unconditionally on device presence (PushNotifier already no-ops without device tokens).
- Opt-out: the push is skipped only when `trophy_beaten` is in `email_opt_outs` (S2F-033 copy says "notices", and
  the switch in S2F-035 covers both). `email_enrolled` is the email-only switch and does not stop pushes, matching
  every other push in the app.
- Copy: title "Your record was beaten"; body `"A #{new_measure} #{species} now holds your #{Longest|Heaviest}
  #{Species} trophy."` using the same measure formatting as S2F-033 (extract one shared helper on the job or
  `TrophyBeatenNotice`, not two copies).
- Url `/trophies` (relative; the iOS shell resolves it against its base URL, `docs/ios_app.md`).
- No change under `ios/`.
- Judge: no Swift change and no new credential: `PushNotifier` already delivers with the APNs keys in the environment and no-ops without them, so `ios: false` and `hard_stop: []` are correct. The push shares S2F-032's one-a-day cap and S2F-035's switch, which meets the strategy rule "No surprise emails or pushes". If S2F-032's revise adds a delay, the push inherits it; no change needed here.

## Out of scope
- A separate per-device or per-push opt-out, or an in-app notification list.
- Any Swift change; push copy localisation.

## Notes for the developer
- Files: `app/jobs/trophy_beaten_notice_job.rb`, `spec/jobs/trophy_beaten_notice_job_spec.rb`, `docs/app_map.yml`
  (trophies notes: "email + push").
- Stub `PushNotifier.notify` with `expect(...).to receive` in the job spec; `spec/requests/push_delivery_chain_spec.rb`
  already covers the chain past it.
- Invariants: signal rule (push args carry no email; `SendPushNotificationJob` args already hold user id, title,
  body, url only); spot privacy (no location in push text).

## Log
- 2026-12-13 refiner: created
- 2026-12-13 judge: approve. 4 criteria in one job spec; shared cap and the trophy_beaten opt-out; no angler name or location in push text; behind trophy_beaten_notice. Develop only after S2F-032 and S2F-033 (both in revise) are approved and merged.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

- 2026-12-13 orchestrator: privacy LOW from S2F-032 audit applies here: spec that the payload has no coordinates or spot name, holder named only by public display name or not at all, and trophy_beaten_notified_at never in profile/JSON output.

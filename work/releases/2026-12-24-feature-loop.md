# Releases 2026-12-24 (feature loop)

## S2F-201: bite mode saves catches offline and sends them later (flag offline_catch_queue, off)
- Card: work/cards/S2F-201-bite-mode-offline-queue.md; PR https://github.com/scottmascio2115/spot2fish_v7/pull/446; merge sha a2e98804c0bee2e1d055304b4944cdc014bd84ba at 2026-12-24T21:20:53Z (merged on GitHub, not through the releaser).
- Previous release (rollback target): v301.
- Flag: offline_catch_queue, off.
- User-visible change: none while the flag is off.
- Release: released. Heroku v302 at 21:51:59Z, together with PRs 440 and 455; post-deploy gate passed (26 curl checks, 76 browser tests); Sentry watch healthy to 22:23:36Z. No rollback.
- Follow-ups: the flag stays off until PR 461 (S2F-205) and S2F-202 are released.

## S2F-205: a catch you deleted stays deleted when your phone sends it again (released)
- Card: work/cards/S2F-205-deleted-catch-stays-deleted.md; PR https://github.com/scottmascio2115/spot2fish_v7/pull/461; head 5726f67a7a0a54d9892a410051bbfd23b790f14f.
- Merged by Scott at 2026-12-25T01:36:41Z, merge sha 13624c0a42f3df7bfe2505501fd1fb7da38d391f. Earlier, at 23:09Z, the releaser's merge command was denied by the Claude Code auto mode classifier and not retried.
- Previous release (rollback target): v303 (a2e98804).
- Release: released. Heroku v304 at 01:40:21Z; post-deploy gate passed (26 curl checks, 76 browser tests; https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51703456962); Sentry watch healthy to 02:13:17Z, 4 checks, no new issues. No rollback.
- Not checked: a live /up/ready after the gate (network policy), the daily prune task, catch logging or deletion in production.
- Migrations: one additive (new table deleted_catch_uuids). Flag: none.
- User-visible change none today, since no page sends a catch UUID while offline_catch_queue is off.
- Rollback: code only, never the migration; keep offline_catch_queue off.

## S2F-206: the security check passes again (simplecov 1.3.3) (released)
- Card: work/cards/S2F-206-simplecov-advisories.md; PR https://github.com/scottmascio2115/spot2fish_v7/pull/464; merged by Scott at 2026-12-25T03:37:45Z, merge sha 69c802528a3ac25b5f44283187342caa30dc6e3e.
- Release: released. Heroku v305 at 03:52:23Z (previous v304, 13624c0a); post-deploy gate passed (26 curl checks, 76 browser tests; https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51720171362); Sentry watch healthy to 04:24:57Z. No rollback. `CI gate` on main was still in progress (XCUITest) at 04:29Z.
- Also in v305: PR 463 (view counts on the agentic workflow page, 311fea36), no release of its own; same gate and watch, no Sentry issues seen.

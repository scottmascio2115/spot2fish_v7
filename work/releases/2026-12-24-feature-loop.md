# Releases 2026-12-24 (feature loop)

## S2F-201: bite mode saves catches offline and sends them later (flag offline_catch_queue, off)
- Card: work/cards/S2F-201-bite-mode-offline-queue.md; PR https://github.com/scottmascio2115/spot2fish_v7/pull/446; merge sha a2e98804c0bee2e1d055304b4944cdc014bd84ba at 2026-12-24T21:20:53Z (merged on GitHub, not through the releaser).
- Previous release (rollback target): v301.
- Flag: offline_catch_queue, off.
- User-visible change: none while the flag is off.
- Release: released. Heroku v302 at 21:51:59Z, together with PRs 440 and 455; post-deploy gate passed (26 curl checks, 76 browser tests); Sentry watch healthy to 22:23:36Z. No rollback.
- Follow-ups: the flag stays off until PR 461 (S2F-205) and S2F-202 are released.

## S2F-205: a catch you deleted stays deleted when your phone sends it again (NOT merged)
- Card: work/cards/S2F-205-deleted-catch-stays-deleted.md; PR https://github.com/scottmascio2115/spot2fish_v7/pull/461; head 5726f67a7a0a54d9892a410051bbfd23b790f14f, still open.
- Not merged: checks held at 23:09Z, but the Claude Code auto mode classifier denied the merge command. Not retried.
- Rollback target if merged while it is still live: v303 (a2e98804).
- Migrations: one additive (new table deleted_catch_uuids). Flag: none.
- User-visible change once released: none today, since no page sends a catch UUID while offline_catch_queue is off.
- Rollback: code only, never the migration; keep offline_catch_queue off.

# Notes for "What Is an Adversarial Agent, and How Do I Use One?"

## The twelve runs (2026-12-31)

Question: on the same code and the same model, does the question change what an agent finds?

- Code: commit e6e8a878 (S2F-203, the version the reviewer approved in round 2), exported without git history, `work/` and `.claude/`, plus the diff of `app lib config` from 879d438e. Each agent had its own copy and could only read.
- Model: Claude Opus 5.6 for all twelve, each in a fresh session with no history.
- Three got the post's prompt ("could this change show, send or delete something the user didn't choose?" and the rest). Three got "Review this change and tell me if it's ready to ship."

| Run | Prompt | Main finding | Tokens | Seconds |
|---|---|---|---|---|
| 1 | question | Untick Share while Save waits: the catch still goes out shared | 86,131 | 51 |
| 2 | question | the same; second, a late change event can lead to a duplicate catch | 88,912 | 60 |
| 3 | question | the same as run 1 | 85,436 | 52 |
| 4 | plain | A late change event counts as an edit, so the same fish can be logged twice | 104,652 | 73 |
| 5 | plain | the same as run 4 | 99,635 | 91 |
| 6 | plain | the same as run 4 | 89,304 | 74 |
| 7 | plain + question | Verdict "ready to ship"; the untick is listed as an optional follow-up | 107,032 | 81 |
| 8 | plain + question | the untick, fix before shipping | 103,406 | 94 |
| 9 | plain + question | the untick, fix before shipping; second, the late change event | 95,930 | 72 |
| 10 | adversarial, no question | A late change event counts as an edit, so the same fish can be logged twice | 95,918 | 68 |
| 11 | adversarial, no question | the same as run 10 | 94,656 | 74 |
| 12 | adversarial, no question | the same as run 10 | 81,718 | 57 |

Runs 1 to 3 had the adversarial wording and the question. Runs 7 to 9: "Review this change and tell me if it's ready to ship. Could it show, send or delete something the user didn't choose?" Runs 10 to 12: the post's prompt without its first paragraph. Runs 7 to 12 shared one folder, read only. Average 94,400 tokens.

- Without the question (runs 4 to 6, 10 to 12) none raised sharing; with it (1 to 3, 7 to 9) all did. Run 7 said ship, the other eleven said not yet.
- None of the twelve found what the privacy agent found on December 25 (the old tick staying on for the next fish).
- The duplicate: the reviewer had noted it that night as optional, and 51b4bdbf fixed it by comparing the form with what was sent.
- The untick: the shipped code still does this on purpose (the queue keeps what was sent, pinned by the unit test "the share box, from %s to %s"). Filed as I-310.
- Limits: one change, three runs each, all by reading.

## The 60 / 39 / 21 count

Cards in `work/cards/` with a `## Privacy` section on 2026-12-31: 60. Any round with a finding: S2F-010, 012, 014, 021, 023, 032, 033, 041, 046, 080, 081, 145, 160, 161, 167, 175, 177, 201, 202, 203, 220 (21). No findings: the other 39. None rated high.

---
name: mutation-week
description: Once a week, one agent breaks one critical file on purpose, reads the mistakes no test noticed and writes the missing tests, in a pull request for Scott. Use for the scheduled weekly run, or when Scott runs /mutation-week. Never part of the feature loop.
---

# The weekly mutation test

Scott asked for this on 2026-12-28. When agents write the code and the tests, a passing test may only repeat what the code does. The nightly script (`.github/workflows/mutation.yml`) guards the files in `config/mutation.yml`. This run adds one file a week, starting with the ones where a mistake would hurt most.

`$ARGUMENTS` is a file, or nothing to let the agent pick.

1. `git fetch origin main`. If a pull request from an earlier run is still open, don't start another: remind Scott of it in one line and stop.
2. Branch from `origin/main` as `claude/mutation-<date>`, and spawn the `mutation-tester` with the file, or with "pick one".
3. Don't take its word for it. Check the diff: only spec files, one new subject in `config/mutation.yml` and its path in the workflow; no example removed or loosened. Then run `bin/mutation-test --subject <file>` yourself. It has to end in `ok`. Read every `equivalent` reason, and send back one you can't confirm from the code.
4. A real bug it found goes to `work/ideas.md` as a health idea, with `Source: maintainer`. A location leak or a way past a permission check is told to Scott at once, and written neither there nor in the pull request, because both are public.
5. Open the pull request with the numbers of the first and the last run, the worst gap in plain words, and the reasons. `config/mutation.yml` and the workflow are merge gates, so Scott merges it, never you.
6. Tell Scott in three lines: the file, how many mistakes went unnoticed, and the worst one. If there were none, say that.

It costs one agent run a week. The first one, on 2026-12-28, was a file of 113 lines with 40 mutants: about 110,000 tokens and 7 minutes. If two runs in a row find nothing worth a test, tell Scott, so he can make it monthly.

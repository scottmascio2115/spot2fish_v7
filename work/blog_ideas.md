# Blog ideas

Ideas for Scott's engineering blog. The `blog-ideator` agents add them, and Scott can add, edit or strike any of them. The `blog-judge` picks from here, and the `blog-post` skill records what it decided. Newest at the bottom.

Status: `new` | `chosen` | `written` | `passed` (with the judge's reason) | `dropped`.

<!--
## B-001: Working title
- Source: scott | app | industry
- Status: new
- Reader can: after reading this, you can ...
- Surprise: the fact that makes an engineer stop, and where it's written down
- Evidence: files, cards, commits, links; and what's missing
- Follows: which published post it picks up from
-->

## B-001: Load testing a real copy of the app on Heroku
- Source: app
- Status: passed (judge 2026-12-26: no second Heroku app and no result yet; the best follow-up to TDD Everything once Scott approves the cost and it has run)
- Reader can: find out how many people one small server handles, and what it costs to ask
- Surprise: not known yet. TDD Everything Part 2 ends by saying the test machine can't answer it.
- Evidence: script/load_test.rb, content/blog/2026-12-31-tdd-everything-heroku-load-testing.md. Missing: the second Heroku app, which costs money and needs Scott's yes.
- Follows: TDD Everything Part 2

## B-002: Moving slow AI answers out of the web request
- Source: app
- Status: passed (judge 2026-12-26: the background job isn't built, so it would be a plan and not a story)
- Reader can: stop a slow outside service from holding a web thread at all
- Surprise: not known yet. Today the third person to ask Skipper at the same moment is turned away, even on a good day.
- Evidence: lib/skipper_slots.rb, content/blog/2027-01-12-tdd-everything-azure-load-testing.md. Missing: the background job itself, which isn't built.
- Follows: TDD Everything Part 3

## B-003: Does a quiet error tracker mean healthy, or broken?
- Source: app
- Status: new (judge 2026-12-26: not yet. Someone has to raise the test error and see it arrive, and the ending decides the post)
- Reader can: after reading this, you can throw one error on purpose in production, check that it reaches your error tracker, and make your deploy check say "no signal" when it can't tell
- Surprise: the 30-minute Sentry watch after each release has said "healthy" since December 17, and Sentry's own count of errors received from December 18 to 23 is 0 a day, after 444 on December 17. The script can't tell "nothing broke" from "nothing arrived". work/releases/2026-12-23.md (section "Sentry: no error events since 2026-12-17"), script/agent_loop/release_watch.rb (`watch` returns `healthy` when no issue is found), work/ideas.md I-163.
- Evidence: the daily counts above; work/decisions.md, 2026-12-25 judge line on I-163 ("reading silence as health") and 2026-12-26 15:34Z ("healthy but weak"); the scheduled job check-ins do arrive (work/triage/2026-12-25-signals.md); /admin/sentry_test, an admin-only page that raises on purpose, already exists (S2F-184). Missing: the ending. I found no record that anyone has pressed the test button. The 12-23 note thinks there were most likely just no errors, but that isn't proven. Scott has to press it and look before this is written; either answer makes the post. The "no signal" verdict isn't built.
- Follows: Roll back first, debug second (the watch it relies on), and post 4, which already says a bad change might not show up in Sentry for a while

## B-004: The test that broke at midnight, nine days before New Year
- Source: app
- Status: new (judge 2026-12-26: 3.75, runner-up; reads best around New Year)
- Reader can: after reading this, you can run your browser tests with the clock set to December 30, and find the date bugs before the date does
- Surprise: a trip test picks a date nine days ahead. At 00:00 UTC on December 23 that became 2027, and the test started crashing on the phone layout, blocking releases with no code change behind it. We already had a nightly run that moves the clock to year end, but it leaves out browser tests, because a browser keeps real time. work/cards/S2F-185-trip-dates-across-new-year.md, docs/test_reliability.md:36 and :86.
- Evidence: main's last green run was 23:51Z on December 22 and the failing run started at 00:13Z (work/releases/2026-12-22.md, "Batch PR 438 re-review"; run 51205902394). The bug was in the test: it called flatpickr's `setDate(date, true)` on a phone, where there's no calendar. Reviewers disagreed on whether anglers could hit it, and a test settled that they can't. Fix in PR 439: fill in the phone's own date field, plus a journey with Playwright's `page.clock` set to December 30 (e2e/journeys.spec.ts, `pickTripDate`). Missing: nothing for the story. It would have cleared itself on January 1, so it reads best around New Year. Keep it clear of post 3, which also ends with the bug being in the test.
- Follows: TDD Everything Part 1

## B-005: The fish that came back after you deleted it
- Source: app
- Status: chosen (judge 2026-12-26: 4.25; goes after the three TDD Everything posts. QA found it, not a user, and it hasn't been tried on a real iPhone. Needs a small Ruby example with its test)
- Reader can: after reading this, you can make a retried save safe in your own app: a unique ID made on the phone, a unique index, and a short-lived record of deleted IDs
- Surprise: the first card accepted a deleted catch coming back as "very rare" (work/cards/S2F-200-repeat-safe-catch-create.md:73). The QA agent then got it 4 times out of 4 by dropping the server's replies, and 2 out of 2 deleting from another device (work/cards/S2F-205-deleted-catch-stays-deleted.md, Why). The ID that stops duplicates is deleted along with the catch, so the server doesn't recognise the retry.
- Evidence: the decision was reversed the next day (work/decisions.md, 2026-12-24 judge line on I-162): a delete is a choice and a resend is automatic, so the delete wins. PR 461, live as v304; app/services/client_catch.rb; spec/requests/catch_client_uuid_spec.rb. A second trap is recorded there too: the re-check under the lock has to skip Rails' query cache or it repeats the old answer. Missing: any real angler's use. The offline queue is only at the admins stage, no angler reported this, and it hasn't been tried on a real iPhone, so the post has to say QA found it, not a user.
- Follows: Keeping a team of AI agents out of each other's way (QA and judge agents disagreeing usefully), or TDD Everything Part 1

## B-006: Four AI reviewers, one form: what each one missed
- Source: industry
- Status: passed (2026-12-31: its story is told in B-008; judge 2026-12-26: 3.75, close; one card and no cost per reviewer. The privacy agent had already flagged the tick in round 1, so fix that order before using it)
- Reader can: after reading this, you can replace "review this again" with a few narrow agents, each given one question and its own evidence (the diff, private data, the running app, a phone screenshot), and re-run them after every fix
- Surprise: the code reviewer approved the offline catch form, then the privacy agent read the same commit and found that a "share with your crew" tick could carry over to the next fish. After that fix the reviewer, the privacy agent, QA (49 scenarios again, plus new ones) and CI all passed one commit, and the visual agent failed it: "Saved on this phone" was pushed off the screen. work/decisions.md, S2F-203 lines of 2026-12-26 03:50Z and 04:35Z; work/cards/S2F-203-catch-form-offline-queue.md, Review, Visual and Privacy.
- Evidence: heads e6e8a878 (review approve, privacy finding) and 51b4bdbf (three passes, visual fail), PR 470, live as v314. The outside argument is whether a second AI review adds anything. GitHub's Copilot now sends one change to several reviewers (https://helpnetsecurity.com/2026/12/01/github-ai-code-review-agents), and a comparison of four review tools on 146 PRs had 93.4% of flagged places caught by only one tool (https://dev.to/_vjk/best-ai-code-reviewer-in-2026-we-ran-4-in-parallel-for-3-weeks-146-prs-679-findings-1c0f; one team, written by an employee of one of the four vendors). Ours split by question, theirs by tool. Missing: the tokens or cost of each reviewer, and a count over all cards of which agent found what; this is one card. The privacy agent rated the tick a low finding, and all of it was caught before release with the flag at admins, so no angler's catch was shared by it. The privacy agent is also set to a different model (`.claude/agents/privacy-auditor.md`), so we can't say whether the narrow question or the model made the difference.
- Follows: Part 2: A deep dive into running a team of AI agents without a supercomputer, which introduces the reviewer and QA agents

## B-007: My prompt injection alarm has only ever caught my own agents
- Source: industry
- Status: passed (judge 2026-12-26: no real attack and no recorded test through the whole loop)
- Reader can: after reading this, you can list every place your agents read a stranger's text, flatten it to one line before it reaches a file they trust, and make an alarm that can only hold work for a person, never approve it
- Surprise: `bin/untrusted-scan` lists five ideas today, and all five are our own agents' notes about our own CI and code: I-014, I-139, I-165, I-195, I-205. One was held for a command-line example in its evidence. That one is about a forecast that probably fails for about 1 in 5 spots, and it has waited for Scott since December 23. work/ideas.md; work/decisions.md, 2026-12-23 judge line on I-139.
- Evidence: script/agent_loop/untrusted_text.rb and its spec; docs/untrusted_input.md; none of the five saved Sentry batches in work/triage/ has a flagged issue, and the triage and market reports say "None seen". Why it matters outside: "Comment and Control", disclosed in April, got three vendors' coding agents to leak keys from GitHub titles, issues and comments (https://cybersecuritynews.com/prompt-injection-via-github-comments/). Missing: any real attack on us, so the post can't say the alarm works against one, only what it costs. A planted test through the whole loop isn't recorded, only unit specs. The 1 in 5 is an estimate, and the live failure isn't confirmed. Fix or clear I-139 before publishing, and don't print the pattern list, because it tells people what to avoid.
- Follows: Why and how I built a team of AI agents for my side project

## B-008: What an adversarial agent is, and how I use them
- Source: scott (2026-12-31, for New Year's Day)
- Status: written (judge 2026-12-31: the catch form of B-006, told through its share box)
- Reader can: after reading this, you can write a second agent whose only job is to find the reason your change shouldn't ship, give it one narrow question, and stop it from holding work over nothing
- Surprise: for the judge to pick. Candidates: the catch form of B-006, approved by the code reviewer and then stopped twice by agents with a narrower question; the trip forecast, held twice by two agents that each approved what the other stopped (work/ideas.md I-055 and I-139).
- Evidence: .claude/agents/flag-reviewer-break.md, .claude/agents/flag-reviewer-anglers.md, .claude/agents/reviewer.md, .claude/agents/privacy-auditor.md, .claude/agents/visual-reviewer.md; work/cards/S2F-203-catch-form-offline-queue.md; work/decisions.md.
- Scope (Scott, 2026-12-31): use examples from the app.
- Follows: Keeping a team of AI agents out of each other's way. Keep it clear of TDD Everything Part 3 (testing an agent's instructions).

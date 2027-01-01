# The blog and LinkedIn series

Scott (2026-12-21): every blog post and LinkedIn post builds on the one before it, so the collection reads as one story of building Spot2Fish with a team of AI agents. Read this file before choosing or writing a post, and add the new post's row when its PR is opened.

Each new post opens by picking up where the last one ended (a line or two, in Scott's voice, not a recap), and ends on the problem or question that leads into the next one. `position` in each post's front matter is its number here. /blog lists the newest post first (Scott, 2026-12-21).

| # | Blog post (slug) | Where it leaves off |
|---|---|---|
| 1 | Why and how I built a team of AI agents (`how-i-built-my-ai-agent-workflow`) | The loop exists and runs on its own. Next question: what does it take to run it? |
| 2 | Running a team of AI agents without a supercomputer (`less-local-compute-for-ai-agents`) | Compute solved: tests in GitHub Actions, agents in the cloud. So why not just run more agents? |
| 3 | Roll back first, debug second (`roll-back-first-debug-second`) | Written first (Dec 19), listed third. A failed release is undone before anyone knows why. |
| 4 | Keeping a team of AI agents out of each other's way (`agents-out-of-each-others-way`) | More agents collide on shared things; main is one lane, six releases a day. With agents shipping that fast, the tests are the only thing between them and production. |
| 5 | Part 2: A deep dive into running a team of AI agents without a supercomputer (`agents-write-github-checks`) | Scott asked for this follow-up to post 2 (2026-12-23), the topic people ask him about most. Judgment goes to Claude, repeatable checks go to GitHub Actions. It all depends on the checks being good, so the agents were pointed at the test suite next. |
| 6 | TDD Everything Part 1: Can You Trust the Tests Your AI Agents Write? (`tdd-everything-code-agents-blog-post`) | Opens from post 5: the agents were pointed at the test suite, and one found a photo bug with a green test next to it. One question holds it together: if I break the thing a test is testing, does it fail? A weekly agent asks it now, and readers get a prompt to set up their own. Everything tested is a file in the repo; the server isn't. |
| 7 | TDD Everything Part 2: Load Testing My Heroku App for 5,000 Users I Don't Have Yet (`tdd-everything-heroku-load-testing`) | Would the app hold up if people showed up? Follows one page, Discover, that loaded about 5,000 spots to show 20: 3.4 s down to 0.13 s on a busy evening. A second server would run out of database connections (`bin/heroku-check`). In that test nobody asked Skipper anything. |
| 8 | TDD Everything Part 3: How Do You Test an AI Agent's Instructions? (`tdd-everything-ai-agent-instructions`) | Scott swapped it in on 2026-12-30. An agent's prompt and the guide it follows disagreed for 11 days. Tests that read the prompts: is the rule still there, do the files it names exist, do two files agree. Then 38 things broken on purpose. They prove a rule is written down, not that an agent follows it. |
| 9 | TDD Everything Part 4: I Built a Fake Azure to See What Breaks When It's Slow (`tdd-everything-azure-load-testing`) | Six questions to a slow Azure hold all three threads for 40 seconds, and the 20 second timeout doesn't help. A fake slow Azure finds it, a limit fixes it: 39 s down to 132 ms. Ends the series. Still open: a real Heroku server under real load, and the other outside services that aren't limited yet. |
| 10 | What Is an Adversarial Agent, and How Do I Use One? (`adversarial-agents`) | A New Year's Day break from the TDD posts. A code reviewer approved a share box that stayed checked for the next fish. Twelve new agents on the same code: the narrow question changed what they found, the adversarial wording mostly did not. Readers get the prompt. Still open: whether unchecking it while Save waits should keep the catch private. |

The "TDD Everything" posts (Scott, 2026-12-26; a fourth since 2026-12-30) replace the planned "Test everything, even your app configurations". They go out in order, because each links the one before it (`spec/models/blog_post_spec.rb` refuses a published post that links an unpublished one).

## Next up

- Post 9 is finished and unpublished: Scott stashed it as Part 4 on 2026-12-30. It leaves two things open that could start the next one: a copy of the app on Heroku to load test, and what happens to Skipper's questions if they move to a background job.

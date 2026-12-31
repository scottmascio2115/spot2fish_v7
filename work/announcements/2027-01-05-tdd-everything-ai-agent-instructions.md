---
source: blog:tdd-everything-ai-agent-instructions
status: draft
blog: content/blog/2027-01-05-tdd-everything-ai-agent-instructions.md
images:
  - path: work/announcements/images/2027-01-05-tdd-everything-ai-agent-instructions/01-two-files.jpg
    alt: Two instruction files that agreed in the morning, until one changed that evening and the other kept the old advice for 15 days
---

# TDD Everything Part 3: How Do You Test an AI Agent's Instructions?

## Post

On testing an AI agent's instructions

For 11 days, the AI agent that checks my database changes worked from out-of-date instructions. No test failed, because none checked them. Now 276 tests do.

The agent's instructions had matched my guide for database changes until the guide changed one evening. Nobody updated the agent. If you rename a method and miss a place that calls it, something breaks. When two pages of English disagree, both still read fine. I got lucky, because the old advice could have left part of my app slow without an error.

So the tests make sure that the rules are still there, that the files they mention exist, and that two files don't disagree. They run in under a second and never call an AI. Then an agent broke the instructions and scripts on purpose, 38 times, to see if the tests would notice. They caught 36 the first time, and all 38 now.

The blog post has two short tests you can copy, and one of them checks your own CLAUDE.md.

TDD Everything Part 3: How Do You Test an AI Agent's Instructions?
https://www.spot2fish.com/blog/tdd-everything-ai-agent-instructions

Most viewed Spot2Fish Engineering Blog posts

1. Keeping a team of AI agents out of each other's way
2. Part 2: A deep dive into running a team of AI agents without a supercomputer
3. Running a team of AI agents without a supercomputer

#AIAgents #SoftwareEngineering #BuildInPublic

## Notes for Scott

- Planned for Tuesday 2027-01-05, after the blog post answers 200. Needs his own "post it".
- Every fact is from the blog post (PR 421 and the contract specs).
- Most viewed list: Scott's /admin table on 2026-12-30, the same order as the list under "All posts" on https://www.spot2fish.com/blog?sort=views. Read it again just before posting; only this list may change.
- Privacy check: no user data, locations or internals. The image is the post's diagram.

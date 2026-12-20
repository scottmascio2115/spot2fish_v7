---
source: weekly
status: draft
blog: content/blog/2026-12-20-how-i-built-my-ai-agent-workflow.md
images:
  - path: work/announcements/images/2026-12-20-how-i-built/01-how-it-grew.jpg
    alt: Timeline of the Spot2Fish agent workflow growing from December 10 to December 15
  - path: work/announcements/images/2026-12-20-how-i-built/02-the-loop.jpg
    alt: Diagram of the agent loop from discovering ideas to building, proving and shipping them
---

# Why and how I built a team of AI agents

## Post

Ten days ago I started building a team of AI agents for Spot2Fish, my fishing app side project. There are 25 of them now, and three nights a week the loop picks a feature, builds it, ships it and watches production without me starting it.

It didn't start that way. The first version had me approving every step, and I took most of those gates out the next day. If an AI workflow needs me at every step, it isn't faster than doing the work myself. A product-judge agent took my seat, and I kept six hard stops for myself, things like secrets, AI spend and deleting user data.

Most of what came after was reacting to what broke. I dropped the release-watcher agent as overkill, then brought it back the day I turned on auto-deploy. Parallel developer agents collided on one test database until each got its own.

The thing that surprised me most was how much the agents lean on the written product strategy. On its second day running alone, the judge sent back a card because it would have counted seeded accounts as real friend activity, which my never-build list rules out.

I wrote up the whole story, with the timeline and diagrams, on the Spot2Fish engineering blog: https://www.spot2fish.com/blog/how-i-built-my-ai-agent-workflow

If you're running agents on your own projects, which gate did you hand over first?

#softwareengineering #aiagents #rubyonrails

## Notes for Scott

- Pairs with the blog post in content/blog/2026-12-20-how-i-built-my-ai-agent-workflow.md. Queued after the rollback post (weekly limit).
- Sources: PR merge dates (99 and 105/107 on Dec 10 ET, 205 Dec 11, 240/248/252/255 Dec 12, 261 Dec 13, 288 Dec 14, 301 Dec 15), work/decisions.md 2026-12-12 judge S2F-020 (never-list: fake activity), /agentic-flow lessons section, 25 files in .claude/agents.
- Please confirm: why you removed the gates on Dec 11 (I wrote it as speed, from your Dec 13 "only good if moving fast") and that the judge's S2F-020 call surprised you.

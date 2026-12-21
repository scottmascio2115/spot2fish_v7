---
source: content/blog/2026-12-20-how-i-built-my-ai-agent-workflow.md
status: draft
blog: content/blog/2026-12-20-how-i-built-my-ai-agent-workflow.md
images:
  - path: work/announcements/images/2026-12-21-ai-agent-team/02-the-loop.jpg
    alt: The Spot2Fish agent loop, from ideas through build, review and checks to release and the production watch
  - path: work/announcements/images/2026-12-21-ai-agent-team/03-hard-stops.jpg
    alt: The six hard stops where the agents must stop and ask me
---

# Why and how I built a team of AI agents

## Post

Every feature I built with an AI coding tool still went through me. I wrote the requirements, read the diff, ran the tests, deployed, then went to check nothing had broken. The coding got fast. Everything around it didn't.

So on December 10 I started handing those jobs to agents for Spot2Fish, my fishing app side project. One comes up with ideas, one turns an idea into small cards, a few developers work in separate git worktrees, then a reviewer, QA, a releaser, and one that watches production after a deploy. There are 25 now. I sat in the middle for about a day, then put a product-judge agent in my chair to score ideas against a strategy doc I finally had to write down. I kept six hard stops for myself, like secrets, AI spend and deleting user data.

The moment it clicked was the loop's second day on its own. The judge sent back a "welcome back" card because it would have counted the app's seeded house accounts as your friends' activity. I hadn't thought of that. My never-build list says no fake activity, and the agent applied it to a case I hadn't pictured.

One gap I know about. Feature flags now widen on their own (admins, 25%, everyone) with two reviewer agents arguing each step, but nothing compares metrics between stages, because the app doesn't have the traffic for that to mean anything yet.

The full story, with the timeline and the six stops: https://www.spot2fish.com/blog/how-i-built-my-ai-agent-workflow

If you've let agents decide what to build and not only how, what rule did you give them first?

#aiagents #rubyonrails #buildinpublic

## Notes for Scott

- Source: the live blog post. Every number (December 10, 25 agents, six hard stops, 25% flag stage, Mon/Wed/Fri loop, the "welcome back" card) is from that post.
- Overlap with the 12-20 launch post: that one led with "I started", listed five lessons and said "approval at every step isn't faster". This one opens with "Every", tells one story (me as bottleneck, then the judge agent), and uses a detail the launch post did not: the seeded-accounts card the judge sent back. It leaves out roll-back-first, the no-supercomputer point and the invariants-in-scripts lesson.
- Round 1: first draft led with the Monday/Wednesday/Friday schedule and listed every agent role. Critique: sounded like a feature tour and the schedule line read as a brochure. Cut the schedule and trimmed the roles.
- Round 2: critique against voice.md: a tidy moral line after the judge story and a question that asked for opinions in general. Removed the moral, kept the "I hadn't thought of that" aside, made the question concrete.
- Round 3: critique against the overlap: first draft's "if the agents need me at every step..." sentence echoed lesson 1 of the launch post, so it became "I sat in the middle for about a day". Checked for em dashes, stock words, three-adjective lists, bold and labelled lines. Trimmed to fit the length.
- Privacy check: passed. No user data, no locations, no employer, no work computer. Images are the blog's own diagrams (timeline, hard stops), no personal data.
- Images: 01 timeline of the loop growing Dec 10 to Dec 15; 03 the six hard stops. Copied from public/blog/how-i-built-my-ai-agent-workflow/ (the-loop diagram left out).

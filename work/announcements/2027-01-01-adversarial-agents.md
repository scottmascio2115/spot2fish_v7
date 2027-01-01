---
source: blog:adversarial-agents
status: posted
urn: urn:li:share:7544749449340833792
approved_by: scott
blog: content/blog/2027-01-01-adversarial-agents.md
images:
  - path: work/announcements/images/2027-01-01-adversarial-agents/01-four-prompts.jpg
    alt: Four prompts, same code. I asked six of the agents whether the code could show, send or delete something the user didn't choose, and all six found a sharing problem. The six I didn't ask found none, even the three told to argue
---

# What Is an Adversarial Agent, and How Do I Use One?

## Post

On the use of adversarial agents

If there's one mistake you can't afford, tell your AI agent to look for it. Don't count on the agent to guess. Telling an AI agent to argue against your code isn't enough to make it find the mistake that worries you most.

It was a checkbox in my fishing app that got me to test that.

A change I was about to ship had a bug. If you shared a catch with your crew, the share box could stay checked, and your next fish would go out to your crew too.

The AI agent that reviews my code approved that change. A second agent caught the bug before it shipped, so nobody's catch got out. That agent has one narrow job, which is to look for ways private data could get out.

I wanted to know if giving an agent one narrow thing to look for is what made the difference, so I had 12 new agents review the same code. I told six of them to find the reason not to ship it, and gave the other six a plain review. Then three agents on each side also got one question: "Could it show, send or delete something the user didn't choose?"

All six agents with the question found the same problem, and it wasn't the one I started with. If you uncheck the share box while the app is still saving, the catch goes out shared anyway.

The six without the question never mentioned sharing, and I'd told three of those to argue.

None of the 12 noticed the box staying checked for the next fish. This was one test on one piece of code, and I knew about that box when I wrote the question, so I wouldn't read too much into it.

I'd still put the question in the prompt. My blog post has the full prompt to copy and a way to check that your agent really catches it.

What Is an Adversarial Agent, and How Do I Use One?
https://www.spot2fish.com/blog/adversarial-agents

Most viewed Spot2Fish Engineering Blog posts

1. Keeping a team of AI agents out of each other's way
2. Part 2: A deep dive into running a team of AI agents without a supercomputer
3. Running a team of AI agents without a supercomputer

#AIAgents #SoftwareEngineering #BuildInPublic

## Notes for Scott

- Scott chose this text, in the new tone, on December 31: "ok lets use the new linkedin post". It goes out Friday, January 1, 8:00 AM ET.
- The posts of December 28 and December 30 are this week's two, so this is a third within seven days and needs your OK to go over the limit.
- Most viewed list: checked against your /admin table and the blog's "All posts" list sorted by views, December 31. Reread before posting, below the "All posts" heading only (the "Latest" link above it isn't part of the order).
- Every fact is from the blog post. No user data, locations or internals. The image is the post's diagram.

---
source: blog:adversarial-agents
status: draft
blog: content/blog/2027-01-01-adversarial-agents.md
images:
  - path: work/announcements/images/2027-01-01-adversarial-agents/01-four-prompts.jpg
    alt: Four prompts, same code. I asked six of the agents whether the code could show, send or delete something the user didn't choose, and all six found a sharing problem. The six I didn't ask found none
---

# What Is an Adversarial Agent, and How Do I Use One?

## Post

On the use of adversarial agents

I had 12 AI agents review my fishing app's code. I asked six if it could send something a user didn't choose. All six found it could share a private catch. The rest missed it.

It was a change that the agent that reviews my code had already approved. Then another agent caught that the box for sharing a fish stayed checked for your next one. It hadn't shipped yet, and nobody's catch got out. I wanted to know why one agent caught it and the other didn't.

So I gave the 12 agents the same code. Half were told to find the reason not to ship it, and half of each group also got one narrow question: "Could it show, send or delete something the user didn't choose?" With the question, all six found that a catch could go out shared even if you'd changed your mind and unchecked the box. Without it, none of the six mentioned sharing. None of the 12 found the leftover box, though. It was only one change, and I already knew about that bug when I wrote the question.

The post has the prompt, so you can copy it and swap in the question that matters for your app.

What Is an Adversarial Agent, and How Do I Use One?
https://www.spot2fish.com/blog/adversarial-agents

Most viewed Spot2Fish Engineering Blog posts

1. Keeping a team of AI agents out of each other's way
2. Part 2: A deep dive into running a team of AI agents without a supercomputer
3. Running a team of AI agents without a supercomputer

#AIAgents #SoftwareEngineering #BuildInPublic

## Notes for Scott

- Planned for Friday, January 1, 8:00 AM ET, only after your "post it" and once the blog post is live.
- The posts of December 28 and December 30 are this week's two, so this is a third within seven days and needs your OK to go over the limit.
- Most viewed list: checked against your /admin table and the blog's "All posts" list sorted by views, December 31. Reread before posting, below the "All posts" heading only (the "Latest" link above it isn't part of the order).
- Every fact is from the blog post. No user data, locations or internals. The image is the post's diagram.

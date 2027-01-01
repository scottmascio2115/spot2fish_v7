---
source: blog:adversarial-agents
status: approved
approved_by: scott
blog: content/blog/2027-01-01-adversarial-agents.md
images:
  - path: work/announcements/images/2027-01-01-adversarial-agents/01-four-prompts.jpg
    alt: Four prompts, same code. I asked six of the agents whether the code could show, send or delete something the user didn't choose, and all six found a sharing problem. The six I didn't ask found none, even the three told to argue
---

# What Is an Adversarial Agent, and How Do I Use One?

## Post

On the use of adversarial agents

I had 12 AI agents review my fishing app's code. I asked six if it could send something a user didn't choose. All six found it could share a private catch. The rest missed it.

Before that, the agent that reviews my code had approved that same code. A second agent, which only looks for ways private data could get out, read it at the same time and caught a different problem from the one in my test. If you shared a fish, the share box could stay checked, and your next fish would go out to your crew too. The code hadn't shipped yet, and nobody's catch got out. I wanted to know if having one narrow job is what made the difference.

So all 12 new agents got the same code. Half were adversarial, meaning I told them to find the reason not to ship it. Half of each group also got one narrow question: "Could it show, send or delete something the user didn't choose?" The six with the question all found the same thing. If you uncheck the share box while the app is still saving, the catch can go out shared anyway. The six without it never mentioned sharing, even the three adversarial ones. None of the 12 noticed the box staying checked for the next fish, though. This was one test on one piece of code, and I wrote the question knowing about that box, so I wouldn't read too much into it.

The post has a prompt with both parts, the arguing and the question. You can copy it and swap in the question that matters for your app.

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

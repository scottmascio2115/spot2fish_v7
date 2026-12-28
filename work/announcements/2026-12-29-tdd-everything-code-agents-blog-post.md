---
source: blog:tdd-everything-code-agents-blog-post
status: posted
urn: urn:li:share:7543391951455379456
approved_by: scott
blog: content/blog/2026-12-29-tdd-everything-code-agents-blog-post.md
images:
  - path: work/announcements/images/2026-12-29-tdd-everything-code-agents-blog-post/01-mutation-testing.jpg
    alt: Mutation testing diagram, break one line and run the tests. First run on photo upload code, 11 of 40 survived
---

# TDD Everything Part 1: Can You Trust the Tests Your AI Agents Write?

## Post

My AI agents write the code and the tests, so I needed to know if those tests would notice a mistake.

Now I have an agent that breaks my code on purpose once a week, one small mistake at a time, and checks if anything goes red. I ran it for the first time this week, on the photo upload code in Spot2Fish, my fishing app. It made 40 mistakes and 11 got past the tests. Three were harmless and eight were real gaps, some bigger than others. The worst was in the backup step that takes the location out of a photo when the first try fails. The code was right, but if somebody had broken it, the tests for it could've stayed green. This is called mutation testing, and I think it matters more now that agents write so many of our tests. The prompt I'd start with is in the post.

TDD Everything Part 1: Can You Trust the Tests Your AI Agents Write?
https://www.spot2fish.com/blog/tdd-everything-code-agents-blog-post

Most viewed Spot2Fish Engineering Blog posts

1. Keeping a team of AI agents out of each other's way
2. Part 2: A deep dive into running a team of AI agents without a supercomputer
3. Running a team of AI agents without a supercomputer

#tdd #testing #aiagents

## Notes for Scott

- Kept short, like your cut of the last one: one line on why, one paragraph and the link.
- Every fact is from the blog post. The 40 and 11 are from the agent's first run, 2026-12-28 (PR 497).
- Most viewed list: read from production view counts on 2026-12-28, about 12:55Z.
- It can't go out until the blog post is live.
- Privacy check: no user data, locations or internals. The image is the post's diagram.

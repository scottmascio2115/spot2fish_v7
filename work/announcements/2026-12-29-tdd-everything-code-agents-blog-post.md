---
source: blog:tdd-everything-code-agents-blog-post
status: draft
blog: content/blog/2026-12-29-tdd-everything-code-agents-blog-post.md
images:
  - path: work/announcements/images/2026-12-29-tdd-everything-code-agents-blog-post/01-mutation-testing.jpg
    alt: Mutation testing diagram, break one line and run the tests. First run on photo location code, 70 of 173 survived
---

# TDD Everything Part 1: Mutation Testing, AI Agents and Even This Blog Post

## Post

When my tests are green, my agents keep moving a change toward production. So I wanted to know if those tests would notice a real problem.

On Spot2Fish, my fishing app, a script made 173 small breaks in the code that strips locations from photos and ran the tests on each one. 70 went unnoticed. Each of those needed a new test or a written reason why it can't matter. It's called mutation testing, and you can try it by hand in a minute. Pick a line your tests cover, change it so it's wrong, and run them. If they're still green, you've found a gap.

TDD Everything Part 1: Mutation Testing, AI Agents and Even This Blog Post
https://www.spot2fish.com/blog/tdd-everything-code-agents-blog-post

Most viewed Spot2Fish Engineering Blog posts

1. Keeping a team of AI agents out of each other's way
2. Part 2: A deep dive into running a team of AI agents without a supercomputer
3. Running a team of AI agents without a supercomputer

#tdd #testing #aiagents

## Notes for Scott

- Kept short, like your cut of the last one: one line on why, one paragraph and the link. The post text is about 1,000 characters, mostly the link and the list.
- The story is the photo location run. Every fact is from the blog post: 173 mutants, 70 survived on the first run, a new test or a written reason for each, and the by-hand check.
- Most viewed list: read from production view counts on 2026-12-28, about 12:55Z.
- Goes with the blog post, so it can't go out until that post is live.
- Left out: the environment variable, the agent specs, and Parts 2 and 3.
- Privacy check: no user data, locations or internals in the text. Image check: the post's diagram (one line of code, two mutants, killed or survived, 173 and 70), no user data.

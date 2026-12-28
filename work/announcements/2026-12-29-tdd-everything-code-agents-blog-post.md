---
source: blog:tdd-everything-code-agents-blog-post
status: draft
blog: content/blog/2026-12-29-tdd-everything-code-agents-blog-post.md
images:
  - path: work/announcements/images/2026-12-29-tdd-everything-code-agents-blog-post/01-mutation-testing.jpg
    alt: Mutation testing diagram, break one line and run the tests. First run on photo location code, 70 of 173 survived
---

# TDD Everything Part 1: How Do I Know My Tests Would Catch a Real Bug?

## Post

I broke my own code 173 times to see if my tests would notice. They missed 70.

It was the code in Spot2Fish, my fishing app, that strips the location out of photos so nobody gives away their spot. A script made one small mistake at a time and ran the tests on each. One of the 70 they missed would have left the whole location in some photos, with every test green. You can try the same thing in a minute. Pick a line your tests cover, break it and run them. If they still pass, you've found a gap. I do the same thing to my AI agents now, by planting a problem and seeing if they catch it.

TDD Everything Part 1: How Do I Know My Tests Would Catch a Real Bug?
https://www.spot2fish.com/blog/tdd-everything-code-agents-blog-post

Most viewed Spot2Fish Engineering Blog posts

1. Keeping a team of AI agents out of each other's way
2. Part 2: A deep dive into running a team of AI agents without a supercomputer
3. Running a team of AI agents without a supercomputer

#tdd #testing #aiagents

## Notes for Scott

- Kept short, like your cut of the last one: one line on why, one paragraph and the link.
- Every fact is from the blog post (173 and 70: work/cards/S2F-144-gps-scrubber-mutant-killing-specs.md).
- Most viewed list: read from production view counts on 2026-12-28, about 12:55Z.
- It can't go out until the blog post is live.
- Privacy check: no user data, locations or internals. The image is the post's diagram.

---
source: blog:tdd-everything-azure-load-testing
status: draft
blog: content/blog/2027-01-12-tdd-everything-azure-load-testing.md
images:
  - path: work/announcements/images/2027-01-12-tdd-everything-azure-load-testing/01-before.jpg
    alt: Timeline of three web threads, all held by questions to Azure for 40 seconds while every other page waits
---

# TDD Everything Part 4: I Built a Fake Azure to See What Breaks When It's Slow

## Post

On testing for a slow AI

A timeout alone won't keep a slow service from locking up your app. My app had a timeout, and six questions to a slow AI still locked it up for 40 seconds.

It was a test. The AI in my fishing app runs on Azure, Microsoft's cloud, and the app gives up on a question after 20 seconds. It gave up on all six, just as it was told to.

But the app can only work on three things at once. The first three questions held everything up for 20 seconds, and the next three did it again. Somebody else, who only wanted to open the feed, waited 39 seconds for it.

I can't ask Microsoft for a bad evening, so one of my AI agents wrote a small fake Azure that's slow on purpose.

The fix was a limit on how many questions can wait at once. Two can, and the rest are told to try again in a moment. On the same bad evening, 95 out of 100 pages came back within 0.13 seconds.

My blog post has a fake slow service you can copy, and a way to work out your own worst case with a pencil.

TDD Everything Part 4: I Built a Fake Azure to See What Breaks When It's Slow
https://www.spot2fish.com/blog/tdd-everything-azure-load-testing

Most viewed Spot2Fish Engineering Blog posts

1. Keeping a team of AI agents out of each other's way
2. Part 2: A deep dive into running a team of AI agents without a supercomputer
3. Running a team of AI agents without a supercomputer

#LoadTesting #SoftwareEngineering #BuildInPublic

## Notes for Scott

- Stashed as Part 4 (Scott, 2026-12-30). No date yet; the blog post is unpublished. Needs his own "post it".
- Every fact is from the blog post. 39 s and 0.13 s are the recorded load test results from 2026-12-26, and a run on 2026-12-30 without the fix gave 39.3 to 39.5 s and 3 failed pages again (three catches being saved; the script stops waiting for those after 30 s), with 276 of 400 pages over 30 s.
- Most viewed list: Scott's /admin table on 2026-12-30 (17, 15, 10), the same order as the list under "All posts" on https://www.spot2fish.com/blog?sort=views. Read it again just before posting; only this list may change.
- Privacy check: no user data, locations or internals. The image is the post's diagram.

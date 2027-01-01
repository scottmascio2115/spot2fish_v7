---
source: blog:tdd-everything-heroku-load-testing
status: posted
urn: urn:li:share:7544046314234368000
approved_by: scott
blog: content/blog/2026-12-31-tdd-everything-heroku-load-testing.md
images:
  - path: work/announcements/images/2026-12-31-tdd-everything-heroku-load-testing/01-discover.jpg
    alt: Diagram of the Discover page, which loaded about 5,000 spots to show 20 before the fix and loads only the 20 after it
---

# TDD Everything Part 2: Load Testing My Heroku App for 5,000 Users I Don't Have Yet

## Post

My fishing app felt fast, but only a handful of people use it. I wanted to know what would happen if 5,000 anglers signed up.

So I filled a copy of Spot2Fish with 5,000 made-up anglers and 10,000 spots, and gave it the traffic of a busy evening. Some pages took more than three seconds. It would've been easy to blame the server, but one page was loading every public spot, about 5,000 of them, just to show 20. With that page and one more like it fixed, 95 out of 100 pages came back within 0.13 seconds, down from 3.4. My agent also wrote a small test that catches the same mistake with only 45 spots. The post has a short script you can run on your own app to look for this.

TDD Everything Part 2: Load Testing My Heroku App for 5,000 Users I Don't Have Yet
https://www.spot2fish.com/blog/tdd-everything-heroku-load-testing

Most viewed Spot2Fish Engineering Blog posts

1. Keeping a team of AI agents out of each other's way
2. Part 2: A deep dive into running a team of AI agents without a supercomputer
3. Running a team of AI agents without a supercomputer

#tdd #loadtesting #rails

## Notes for Scott

- Scott approved this version on 2026-12-30 at 9:11 AM ET ("once 487 gets deployed we can post the linked in comment"): it goes out as soon as the blog post answers 200, not on Thursday.
- Every fact is from the blog post.
- Most viewed list: all-time views from Scott's /admin table on 2026-12-30 (17, 15, 10). https://www.spot2fish.com/blog?sort=views gives the same order, but only in the list under "All posts": the "Latest" link above it is not part of the ranking. Read again just before posting; only this list may change.
- Privacy check: no user data, locations or internals. The image is the post's diagram.

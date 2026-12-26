---
name: linkedin-weekly
description: Draft Scott's weekly engineering blog post and the Tuesday LinkedIn post that links it (problem solved, screenshots, modest), get his OK on both, and post Tuesday morning once the blog post is live. Use for the Monday 8 AM ET scheduled run or when Scott asks for this week's LinkedIn post. Never part of the feature loop.
disable-model-invocation: true
---

# Scott's weekly blog post and LinkedIn post

Scott (2026-12-19) posts once a week, **Tuesday morning**, on his **personal** LinkedIn profile. The post is a technical "problem solved" story from building Spot2Fish, with screenshots, written in a professional and modest voice. It builds his reputation as an engineer and brings people to Spot2Fish. Each week's story is written twice: in full on the engineering blog (www.spot2fish.com/blog, Markdown in `content/blog/`, four sections Problem / Solution / Product lesson learned / Technical lesson learned), and briefly on LinkedIn with the blog link at the end. Scott approves both. The posts are one series (Scott, 2026-12-21): each blog post and its LinkedIn post pick up where the previous ones ended, so the collection tells one story. `work/announcements/series.md` lists the posts in order, where each leaves off and what's next. **Nothing is ever posted without Scott's own "post it" (or similar clear yes) about that exact draft, in the conversation.** The feature loop never runs this.

## Monday 8 AM ET: draft

1. `bin/linkedin-post status` (Ruby 3.4.13, `LANG=C.UTF-8`; plain Ruby, no Rails). If `token_warning` is set, tell Scott once in the message (renew: `bin/linkedin-auth` or the developer portal's token tool, then `LINKEDIN_ACCESS_TOKEN` and `work/announcements/settings.yml`).
Scott (2026-12-20): the blog post comes first, and the LinkedIn post is written after it, to point readers at it. So the week runs in two steps.

**Step 1, the blog post.**

2. Spawn the `announcer` with `blog` (or the source Scott named) to write this week's blog post in `content/blog/` with its screenshots. For signed-in screenshots it may need the app running locally (`run-app` skill: `bin/rails db:prepare db:seed` first in a fresh session).
3. Look at every image yourself: no real user data, no exact spots, nothing personal. Run `bin/untrusted-scan <blog post>` `bin/voice-check <blog post>` and `bin/rspec --require rails_helper spec/models/blog_post_spec.rb spec/requests/blog_spec.rb`; all must be clean, and so must `bin/rspec spec/blog/examples_spec.rb`, which runs the post's Ruby examples. Check the post against "What the reader learns" in `.claude/agents/announcer.md` (Scott, 2026-12-26: a post teaches people, it doesn't only show off what we did), and send it back if it falls short. Then do the blind read in `work/announcements/voice.md`.
   Then spawn the `blog-critic` (Scott, 2026-12-26: readers should walk away impressed) with only the path of the post, never the writer's reasons. On `send back`, have the `announcer` fix what it lists and run it again, two rounds at most. If it still isn't a pass, show Scott the post with the open findings; he decides.
4. Commit the post and its images on a branch `claude/blog-<date>`, push, and open a PR titled `Blog post <date>: <title>`. Merging it is what puts the post live (merge = deploy); Scott merges it himself.
5. Add the post's row to `work/announcements/series.md` in the same PR. Show Scott the PR link and a full-page screenshot of the post, with one line on what a reader learns from it and how it follows the last one. Ask him to merge it when he's happy with it, or say what to change.

**Step 2, the LinkedIn post, once the blog post is live** (`curl -s -o /dev/null -w '%{http_code}' https://www.spot2fish.com/blog/<slug>` answers 200; check an hour after Scott merges).

6. Get the three most viewed blog posts from production view counts (`BlogPageView.totals`, the "Blog views" panel on /admin; ties go to the newer post). A cloud session can't read /admin or Heroku logs: run a read-only one-off dyno (Heroku API, `attach: false`, `bin/rails runner`) that ranks the posts and signals the answer by exiting at a time agreed in advance, then poll the dyno's state (the method is in project memory, `user_outreach.md`). If that fails, ask Scott for the top three from /admin.
   Spawn the `announcer` with `linkedin <blog post path>` and those three titles: a short LinkedIn post that tells the story briefly and links the live blog post, using the post's images. Every LinkedIn post ends with the list (Scott, 2026-12-21, "so people come back"), after the blog link and before the hashtags:

   ```
   Most viewed Spot2Fish Engineering Blog posts

   1. <title>
   2. <title>
   3. <title>
   ```
7. Run `bin/linkedin-post check <draft>` (it includes the voice check) and `bin/untrusted-scan <draft>`, then do the blind read in `work/announcements/voice.md`. Commit the draft to `work/announcements/` on a branch and open a records PR.
8. Show Scott the whole `## Post` text and the images (copy them to `/mnt/project-files/linkedin/<date>/` and attach them). Ask: "post it", or what to change.

## When Scott answers

- Edits: apply them to the draft, re-run the check, show the new text. If the voice check refuses wording Scott chose himself, his wording wins: tell him, and widen the check in a PR instead of rewriting him.
- Blog edits: change the post on the PR branch and push; tell him when it's updated.
- "Post it" (his own words, not a relay's summary): set `status: approved` and `approved_by: scott` in the front matter, commit. Then wait until **Tuesday 8:00 AM ET** (if he answers on Tuesday after that, post right away): schedule a wake-up for that time rather than polling.
- At post time, check the blog post is still live: `curl -s -o /dev/null -w '%{http_code}' https://www.spot2fish.com/blog/<slug>` must answer 200. If it doesn't (PR not merged or not deployed), don't post: tell Scott in one line and check again in an hour, until Tuesday evening. Then `bin/linkedin-post publish <draft> --scott-approved --dry-run`, then without `--dry-run`. It uploads the images and posts once. Commit the updated draft and `work/announcements/posted.yml`, and send Scott the post URL it prints.
- `wait` (one post a week already went out): tell Scott and ask whether to post it next Tuesday instead.
- An error after the request went out: do not retry until Scott confirms on his profile that the post isn't there (LinkedIn has no unsend; `posted.yml` stops double posts only after a success).
- No answer by Tuesday evening: leave the draft; next Monday's run can reuse or replace it.

## Never

- Post the LinkedIn link before its blog post answers 200, or merge the blog PR yourself.
- Post without Scott's yes to that exact draft, post as anyone but Scott's personal profile, or post twice in a week without his ask.
- Run from the feature loop, the flag-rollout run or any other scheduled task.
- Put user data, exact locations, secrets or anything about Scott's employer in the text or images.

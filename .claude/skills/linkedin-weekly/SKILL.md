---
name: linkedin-weekly
description: Draft Scott's weekly engineering blog post and the Tuesday LinkedIn post that links it (problem solved, screenshots, modest), get his OK on both, and post Tuesday morning once the blog post is live. Use for the Monday 8 AM ET scheduled run or when Scott asks for this week's LinkedIn post. Never part of the feature loop.
disable-model-invocation: true
---

# Scott's weekly blog post and LinkedIn post

Scott (2026-12-19) posts once a week, **Tuesday morning**, on his **personal** LinkedIn profile. The post is a technical "problem solved" story from building Spot2Fish, with screenshots, written in a professional and modest voice. It builds his reputation as an engineer and brings people to Spot2Fish. Each week's story is written twice: in full on the engineering blog (www.spot2fish.com/blog, Markdown in `content/blog/`, four sections Problem / Solution / Product lesson learned / Technical lesson learned), and briefly on LinkedIn with the blog link at the end. Scott approves both. **Nothing is ever posted without Scott's own "post it" (or similar clear yes) about that exact draft, in the conversation.** The feature loop never runs this.

## Monday 8 AM ET: draft

1. `bin/linkedin-post status` (Ruby 3.4.13, `LANG=C.UTF-8`; plain Ruby, no Rails). If `token_warning` is set, tell Scott once in the message (renew: `bin/linkedin-auth` or the developer portal's token tool, then `LINKEDIN_ACCESS_TOKEN` and `work/announcements/settings.yml`).
2. Check `work/announcements/queue.yml` first. If it lists a draft that isn't posted yet, this week's post is the first one there: skip the announcer, make sure its blog post is live (or its blog PR is open), re-run the checks in step 3 and show it to Scott in step 5. Only when the queue is empty, spawn the `announcer` with `weekly` (it writes the blog post and the LinkedIn draft) (or the source Scott named). For signed-in screenshots it may need the app running locally (`run-app` skill: `bin/rails db:prepare db:seed` first in a fresh session).
3. Look at every image yourself before showing it to Scott: no real user data, no exact spots, nothing personal. Run `bin/linkedin-post check <draft>`, `bin/untrusted-scan <draft> <blog post>` and `bin/rspec --require rails_helper spec/models/blog_post_spec.rb spec/requests/blog_spec.rb`; all must be clean. Add the blog post to nothing else: `content/blog/**` is already in `docs/app_map.yml`.
4. Commit the blog post, its images and the LinkedIn draft on a branch `claude/blog-<date>`, push, and open a PR titled `Blog post <date>: <title>`. Merging it is what puts the blog post live (merge = deploy); Scott merges it himself once he likes the post. The PR is not the LinkedIn approval.
5. Show Scott the PR link (the blog post renders in it), the whole LinkedIn `## Post` text and the images (copy them to `/mnt/project-files/linkedin/<date>/` and attach them), with one line on why this story. Ask him to merge the blog post when he's happy with it and to say "post it" for the LinkedIn text, or what to change.

## When Scott answers

- Edits: apply them to the draft, re-run the check, show the new text.
- Blog edits: change the post on the PR branch and push; tell him when it's updated.
- "Post it" (his own words, not a relay's summary): set `status: approved` and `approved_by: scott` in the front matter, commit. Then wait until **Tuesday 8:00 AM ET** (if he answers on Tuesday after that, post right away): schedule a wake-up for that time rather than polling.
- After a post goes out, remove its line from `work/announcements/queue.yml` in the same commit as `posted.yml`.
- At post time, first check the blog post is live: `curl -s -o /dev/null -w '%{http_code}' https://www.spot2fish.com/blog/<slug>` must answer 200. If it doesn't (PR not merged or not deployed), don't post: tell Scott in one line and check again in an hour, until Tuesday evening. Then `bin/linkedin-post publish <draft> --scott-approved --dry-run`, then without `--dry-run`. It uploads the images and posts once. Commit the updated draft and `work/announcements/posted.yml`, and send Scott the post URL it prints.
- `wait` (one post a week already went out): tell Scott and ask whether to post it next Tuesday instead.
- An error after the request went out: do not retry until Scott confirms on his profile that the post isn't there (LinkedIn has no unsend; `posted.yml` stops double posts only after a success).
- No answer by Tuesday evening: leave the draft; next Monday's run can reuse or replace it.

## Never

- Post the LinkedIn link before its blog post answers 200, or merge the blog PR yourself.
- Post without Scott's yes to that exact draft, post as anyone but Scott's personal profile, or post twice in a week without his ask.
- Run from the feature loop, the flag-rollout run or any other scheduled task.
- Put user data, exact locations, secrets or anything about Scott's employer in the text or images.

---
name: linkedin-weekly
description: Draft Scott's weekly Tuesday LinkedIn post (problem solved, screenshots, modest), get his OK, and post it Tuesday morning. Use for the Monday 8 AM ET scheduled run or when Scott asks for this week's LinkedIn post. Never part of the feature loop.
disable-model-invocation: true
---

# Scott's weekly LinkedIn post

Scott (2026-12-19) posts once a week, **Tuesday morning**, on his **personal** LinkedIn profile. The post is a technical "problem solved" story from building Spot2Fish, with screenshots, written in a professional and modest voice. It builds his reputation as an engineer and brings people to Spot2Fish. **Nothing is ever posted without Scott's own "post it" (or similar clear yes) about that exact draft, in the conversation.** The feature loop never runs this.

## Monday 8 AM ET: draft

1. `bin/linkedin-post status` (Ruby 3.4.13, `LANG=C.UTF-8`; plain Ruby, no Rails). If `token_warning` is set, tell Scott once in the message (renew: `bin/linkedin-auth` or the developer portal's token tool, then `LINKEDIN_ACCESS_TOKEN` and `work/announcements/settings.yml`).
2. Spawn the `announcer` with `weekly` (or the source Scott named). For signed-in screenshots it may need the app running locally (`run-app` skill: `bin/rails db:prepare db:seed` first in a fresh session).
3. Look at every image yourself before showing it to Scott: no real user data, no exact spots, nothing personal. Run `bin/linkedin-post check <draft>` and `bin/untrusted-scan <draft>`; both must be clean.
4. Commit the draft and its images on a branch `claude/linkedin-<date>`, push, and open a PR titled `LinkedIn post <date>: <working title>` (records only; it is the archive, not the approval).
5. Show Scott the whole `## Post` text and attach the images (copy them to `/mnt/project-files/linkedin/<date>/` and attach them), with one line on why this story. Ask: "post it", or what to change.

## When Scott answers

- Edits: apply them to the draft, re-run the check, show the new text.
- "Post it" (his own words, not a relay's summary): set `status: approved` and `approved_by: scott` in the front matter, commit. Then wait until **Tuesday 8:00 AM ET** (if he answers on Tuesday after that, post right away): schedule a wake-up for that time rather than polling.
- At post time: `bin/linkedin-post publish <draft> --scott-approved --dry-run`, then without `--dry-run`. It uploads the images and posts once. Commit the updated draft and `work/announcements/posted.yml`, and send Scott the post URL it prints.
- `wait` (one post a week already went out): tell Scott and ask whether to post it next Tuesday instead.
- An error after the request went out: do not retry until Scott confirms on his profile that the post isn't there (LinkedIn has no unsend; `posted.yml` stops double posts only after a success).
- No answer by Tuesday evening: leave the draft; next Monday's run can reuse or replace it.

## Never

- Post without Scott's yes to that exact draft, post as anyone but Scott's personal profile, or post twice in a week without his ask.
- Run from the feature loop, the flag-rollout run or any other scheduled task.
- Put user data, exact locations, secrets or anything about Scott's employer in the text or images.

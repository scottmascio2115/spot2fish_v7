# Announcements

Scott's LinkedIn posts, drafted by the `announcer` agent. Each post is one file, `<YYYY-MM-DD>-<slug>.md`, with its screenshots in `images/<YYYY-MM-DD>-<slug>/`. The `status` in the front matter moves `draft` -> `approved` -> `posted` (or `skip`).

- **Weekly** (`linkedin-weekly` skill, scheduled Mondays 8 AM ET): a modest, technical "problem solved" story, written in full as an engineering blog post (`content/blog/`, live at www.spot2fish.com/blog once Scott merges its PR) and briefly as a LinkedIn post for Scott's personal profile that links the blog post at the end. He approves both, and the LinkedIn post goes out Tuesday morning once the blog post is live.
- **By hand:** `/announce <card | flag | PR | commit range>`.

Nothing is posted without Scott's "post it" about that exact draft (`bin/linkedin-post publish --scott-approved`). The feature loop never drafts or posts.

`queue.yml` is the posting order Scott set for drafts already written; the Monday run takes the first one before drafting anything new.

`settings.yml` holds the pacing (1 post a week) and the token's expiry date. `posted.yml` lists every post that went out (source, draft, LinkedIn URN, time) and stops a draft being posted twice.

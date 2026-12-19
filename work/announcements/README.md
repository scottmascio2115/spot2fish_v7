# Announcements

Scott's LinkedIn posts, drafted by the `announcer` agent. Each post is one file, `<YYYY-MM-DD>-<slug>.md`, with its screenshots in `images/<YYYY-MM-DD>-<slug>/`. The `status` in the front matter moves `draft` -> `approved` -> `posted` (or `skip`).

- **Weekly** (`linkedin-weekly` skill, scheduled Mondays 8 AM ET): a modest, technical "problem solved" post with screenshots for Scott's personal profile. He approves it in the conversation, and it goes out Tuesday morning.
- **By hand:** `/announce <card | flag | PR | commit range>`.

Nothing is posted without Scott's "post it" about that exact draft (`bin/linkedin-post publish --scott-approved`). The feature loop never drafts or posts.

`settings.yml` holds the pacing (1 post a week) and the token's expiry date. `posted.yml` lists every post that went out (source, draft, LinkedIn URN, time) and stops a draft being posted twice.

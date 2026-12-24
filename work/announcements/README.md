# Announcements

Scott's LinkedIn posts, drafted by the `announcer` agent. Each post is one file, `<YYYY-MM-DD>-<slug>.md`, with its screenshots in `images/<YYYY-MM-DD>-<slug>/`. The `status` in the front matter moves `draft` -> `approved` -> `posted` (or `skip`).

- **Weekly** (`linkedin-weekly` skill, scheduled Mondays 8 AM ET): a modest, technical "problem solved" story, written in full as an engineering blog post (`content/blog/`, live at www.spot2fish.com/blog once Scott merges its PR) first. Once Scott has merged it and it is live, the LinkedIn post is written to point at it: a short version of the story for his personal profile, with the blog link at the end. He approves each one (Scott, 2026-12-20).
- **By hand:** `/announce <card | flag | PR | commit range>`.

Nothing is posted without Scott's "post it" about that exact draft (`bin/linkedin-post publish --scott-approved`). The feature loop never drafts or posts.

Every post has to sound like the ones Scott approved. `voice.md` is the guide, `voice_reference.yml` lists the approved posts, and `bin/voice-check` compares a draft with them (also in CI, and inside `bin/linkedin-post check` and `publish`).

`settings.yml` holds the pacing (1 post a week) and the token's expiry date. `posted.yml` lists every post that went out (source, draft, LinkedIn URN, time) and stops a draft being posted twice.

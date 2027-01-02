# Announcements

Scott's LinkedIn posts, drafted by the `announcer` agent. Each post is one file, `<YYYY-MM-DD>-<slug>.md`, with its screenshots in `images/<YYYY-MM-DD>-<slug>/`. The `status` in the front matter moves `draft` -> `approved` -> `posted` (or `skip`).

- **Twice a week** (`blog-post` skill, scheduled Mondays and Thursdays for Tuesday and Friday, or whenever Scott gives a topic): an idea that the `blog-judge` finds worth it is written in full for the engineering blog (`content/blog/`), read by the `blog-critic`, checked as a page by the `blog-ux-reviewer`, and told briefly in a LinkedIn post that links it. Scott reviews both before either goes out.
- **By hand:** `/announce <card | flag | PR | commit range>`.

Nothing is posted without Scott's "post it" about that exact draft (`bin/linkedin-post publish --scott-approved`). The feature loop never drafts or posts.

Every post has to sound like the ones Scott approved. `voice.md` is the guide, `voice_reference.yml` lists the approved posts, and `bin/voice-check` compares a draft with them (also in CI, and inside `bin/linkedin-post check` and `publish`).

`settings.yml` holds the pacing (2 posts a week), the hashtags and the token's expiry date. `posted.yml` lists every post that went out (source, draft, LinkedIn URN, time) and stops a draft being posted twice.

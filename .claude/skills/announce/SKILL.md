---
name: announce
description: Draft a LinkedIn post for Scott's profile about one shipped feature or change via the announcer subagent. Use only when Scott runs /announce or asks for a LinkedIn draft outside the weekly run.
disable-model-invocation: true
---

# Announce: draft a LinkedIn post

`$ARGUMENTS` is the source: a card path, a flag name, a PR number/URL, or a commit range (or `weekly`). If it's empty, list the last 5 merged PRs (`gh api 'repos/{owner}/{repo}/pulls?state=closed&sort=updated&direction=desc&per_page=10'`, merged only) and ask Scott which one.

1. Spawn the `announcer` subagent with the source in its prompt.
2. When it returns, check the images yourself, do the blind read in `work/announcements/voice.md`, then show Scott the path, the full `## Post` section and the images.
3. Offer edits (tone, length, hook). Apply them to the same file and re-run `bin/linkedin-post check <draft>`.
4. Only if Scott says to post it: set `status: approved` and `approved_by: scott`, then `bin/linkedin-post publish <draft> --scott-approved` and show him the post URL. Pacing (one a week) still applies; ask him before going past it.

Hard rule: never post without Scott's own words asking for it in this conversation. The weekly post follows the `linkedin-weekly` skill. The feature loop never drafts or posts.

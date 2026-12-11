---
name: announce
description: Draft (never post) a LinkedIn post about a shipped feature via the announcer subagent. Use only when Scott runs /announce or asks for a LinkedIn draft.
disable-model-invocation: true
---

# Announce: draft a LinkedIn post

`$ARGUMENTS` is the source: a card path, a PR number/URL, or a commit range. If it's empty, list the last 5 merged PRs (`gh api 'repos/{owner}/{repo}/pulls?state=closed&sort=updated&direction=desc&per_page=10'`, merged only) and ask Scott which one.

1. Spawn the `announcer` subagent with the source in its prompt.
2. When it returns, show Scott the path and the full `## Post` section so he can read it here.
3. Offer edits (tone, length, hook). Apply them to the same file.

Hard rule: this skill and its agent only write a draft file. Never post to LinkedIn or any other site, never call a LinkedIn API, never open a browser to post, and never commit the draft unless Scott asks. Scott posts by hand.

---
name: announce
description: Draft a LinkedIn post about a shipped feature via the announcer subagent, by hand. Use only when Scott runs /announce or asks for a LinkedIn draft. (The feature loop drafts and posts on its own at step 8d.)
disable-model-invocation: true
---

# Announce: draft a LinkedIn post

`$ARGUMENTS` is the source: a card path, a flag name, a PR number/URL, or a commit range. If it's empty, list the last 5 merged PRs (`gh api 'repos/{owner}/{repo}/pulls?state=closed&sort=updated&direction=desc&per_page=10'`, merged only) and ask Scott which one.

1. Spawn the `announcer` subagent with the source in its prompt.
2. When it returns, show Scott the path and the full `## Post` section so he can read it here.
3. Offer edits (tone, length, hook). Apply them to the same file and re-run `bin/linkedin-post check <draft>`.
4. Only if Scott says to post it: set `status: approved` and `approved_by: scott` in its front matter, then `bin/linkedin-post publish <draft> --scott-approved` (Scott's words here are the approval, so it counts toward `LinkedIn approvals first`; the script still refuses a draft that fails its checks, a source already posted, or a day's post already out). Show him the post URL it prints.

Hard rule: never post without Scott's words in this conversation asking for it. The automatic path (a feature reaching everyone) is the feature loop's step 8d, not this skill.

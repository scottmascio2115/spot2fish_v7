---
name: release-notes
description: Draft App Store "What's New" text and a changelog entry from merged PRs via the release-notes-writer subagent. Use only when Scott runs /release-notes or asks for release notes.
disable-model-invocation: true
---

# Release notes: draft App Store and changelog text

`$ARGUMENTS` is `since <tag|sha|date>`, a commit range, or PR numbers. Empty means "since the newest `v*` tag" (or the last 14 days if there is none).

1. Spawn the `release-notes-writer` subagent with the arguments in its prompt.
2. Show Scott the path and the full App Store "What's New" block so he can read it here.
3. Offer edits (length, order, tone) and apply them to the same file.

Hard rule: draft only. Never submit to App Store Connect, never tag, never edit `CHANGELOG.md` or commit unless Scott asks.

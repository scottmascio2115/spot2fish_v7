---
name: seo-refresh
description: Refresh copy on the public species, spot-hub, FAQ and best-times pages with sourced fishing content via the seo-writer subagent. Use when Scott runs /seo-refresh or asks to improve SEO page content.
disable-model-invocation: true
---

# SEO refresh: better public page copy

`$ARGUMENTS`: `species <name|all>`, `state <XX>`, `faq`, `best-times`, `spot-finder`, or `audit` (default: `audit`, report only).

1. Spawn the `seo-writer` subagent with the target.
2. Show Scott the plan path, a short before/after for the main page, the sources, and the spec result.
3. Scott reviews `git diff` and commits; offer to open a PR when he says so.

Hard rule: copy only (content YAML and static view text). Never edit user-written spot text, queries, routes, or JSON-LD structure; never commit or deploy.

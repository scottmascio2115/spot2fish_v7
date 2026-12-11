---
name: privacy-audit
description: Audit a diff, branch, or PR for spot-location and user-data leaks via the privacy-auditor subagent. Use when Scott runs /privacy-audit, and before merging anything that touches spots, maps, public pages, or params.
---

# Privacy audit: check a change for leaks

`$ARGUMENTS`: a PR number, branch, or commit range. Empty means `main...HEAD` plus uncommitted changes.

1. Spawn the `privacy-auditor` subagent with the target.
2. Show its report as is. For each HIGH finding, offer to fix it in a follow-up (a normal edit you make, not the auditor).

The auditor is read-only. It never edits code or comments on GitHub.

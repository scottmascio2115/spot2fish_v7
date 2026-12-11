---
name: mod-queue
description: Pre-screen pending content reports with keep/remove suggestions and location-leak flags via the moderation-assistant subagent. Use when Scott runs /mod-queue or asks for help with the reports queue.
disable-model-invocation: true
---

# Mod queue: suggestions for the reports queue

`$ARGUMENTS`: empty (development data) or `prod` (prints a read-only runner script for Scott to run on Heroku and paste back).

1. Spawn the `moderation-assistant` subagent with the mode.
2. Show Scott the summary line and the location-leak and over-24h rows first.
3. Scott decides each item in `/admin/reports`.

Hard rule: suggestions only. Never allow, remove, delete, or edit any record, never contact a user, never connect to production yourself, never commit (`work/moderation/` is gitignored).

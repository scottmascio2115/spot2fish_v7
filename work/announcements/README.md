# Announcements

LinkedIn posts about shipped features, written by the `announcer` agent. One file per post: `<YYYY-MM-DD>-<slug>.md`, with `status` in its front matter: `draft` -> `approved` -> `posted` (or `skip`).

- **By hand:** `/announce <card | flag | PR | commit range>` drafts one; it is posted only if Scott says so in that conversation.
- **In the loop** (`docs/agent_workflow.md` step 8d): when a feature's flag reaches everyone, the announcer drafts the post and `bin/linkedin-post publish` posts it as the Spot2Fish LinkedIn company page (the `LinkedIn author` setting). While `LinkedIn approvals first` remain, each post first goes to Scott as a `LinkedIn post:` PR, and his merge is the approval; after that the loop posts by itself, at most one a day and three a week.

`posted.yml` lists every post that went out (source, draft, LinkedIn URN, time). It is what stops a feature being posted twice; never edit it by hand except to remove a post Scott deleted on LinkedIn.

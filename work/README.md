# work/

Drafts and reports written by the standalone agents in `.claude/agents/`. Nothing here is published automatically; Scott reviews and acts.

| Folder | Agent (command) | Committed? |
| --- | --- | --- |
| `release_notes/` | release-notes-writer (`/release-notes`) | yes, when Scott wants |
| `triage/` | triager (`/triage`, and `/feature-loop sentry`: `<date>-sentry.json` is that week's intake batch) | yes |
| `feedback/` | feedback-analyst (`/feedback`) | no, gitignored (quotes from users) |
| `seo/` | seo-writer (`/seo-refresh`) | yes |
| `moderation/` | moderation-assistant (`/mod-queue`) | no, gitignored (reported content) |
| `evals/skipper/` | skipper-evaluator (`/eval-skipper`) | yes (`questions.yml` is the fixed set) |
| `starter_feed/` | starter-feed-curator (`/curate-feed`) | yes |
| `market/` | market-scout (`/feature-loop scout`, weekly before a brainstorm): `sources.yml` is Scott's list of apps and sites, `<date>.md` the reports | yes |
| `ideas.md` | triager and feedback-analyst append health/feature ideas for `/feature-loop` | yes |
| `blog_ideas.md` | blog-ideator adds, blog-judge picks (`/blog-post`) | yes |
| `strategy.md` | Scott; the product judge scores ideas against it | yes |
| `decisions.md` | feature loop: every call made without Scott (judge, releaser) | yes |
| `metrics/` | optional analytics exports from Scott for the product judge | yes, aggregates only |

`privacy-auditor` (`/privacy-audit`) writes no file; its reply is the report.

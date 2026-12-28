---
id: S2F-232
title: The security check passes again (nokogiri 1.19.8)
status: in_dev
idea: I-260
branch: card/S2F-232-nokogiri-security-bump
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: []
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
bundle-audit reports three High advisories against nokogiri 1.19.7, all fixed in 1.19.8: GHSA-gqcm-cgjr-rj43 (excessive memory use in `Nokogiri::HTML5`), GHSA-6hw9-9f4r-6qjx and GHSA-m2m9-x8hc-cr69 (entity expansion, JRuby only, so not us). It now fails on every branch and blocks every merge, so this ships before any other card.

## Acceptance criteria
1. Given the current advisory database, bundle-audit reports no vulnerabilities.
   Verify: `bin/bundle-audit check --update` (CI job "Brakeman + bundle-audit"); exits 1 before the bump, 0 after
2. Link cards still get their title, description and image from the linked page.
   Verify: unit: `spec/jobs/unfurl_link_job_spec.rb`, `spec/jobs/unfurl_link_job_fetch_spec.rb`
3. Skipper replies and blog posts still render their formatting, and unsafe HTML is still removed.
   Verify: unit: `spec/helpers/ai_helper_spec.rb` · integration: `spec/requests/blog_spec.rb`

## Design decisions
- nokogiri to 1.19.8 and nothing else, not 1.20.0: this is the smallest version that fixes all three advisories.
- `Gemfile.lock` only. nokogiri is a transitive dependency, so add no `Gemfile` line.
- Use `bundle lock --update nokogiri --conservative --patch`. The diff is six lines: the source gem and the five platform gems. Any other changed line is a mistake.
- Never ignore an advisory, and change no gate or threshold.
- No new spec: the failing audit is the red step, and the specs above already cover our use of the gem.

## Out of scope
- nokogiri 1.20.0 and other gem updates.
- Changes to `UnfurlLinkJob` or the sanitizing helpers.

## Notes for the developer
- `source /tmp/env.sh` before Ruby, then `bundle install` to load the new gem before running specs.
- Our use: `app/jobs/unfurl_link_job.rb` parses fetched pages with `Nokogiri::HTML`; `app/helpers/ai_helper.rb` and `app/helpers/blog_helper.rb` call Rails' `sanitize`.
- It is a native gem that runs in production: the full suite and `runtime-smoke.yml` in CI are the proof that it loads.
- `bin/verify --fast` maps no specs to a lockfile change, so run the named specs yourself.
- Invariants (spot privacy, feed seed/anchor, Skipper caps, N+1, `ensure_eula!`): none touched.

## Log
- 2026-12-28 refiner: created from I-260
- 2026-12-28 judge: approve (gate 1 round 1): ships first; the named command changes exactly six lockfile lines, and the audit is clean on that lockfile

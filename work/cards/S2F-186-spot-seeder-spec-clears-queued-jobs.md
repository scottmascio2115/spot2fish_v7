---
id: S2F-186
title: spot_seeder_spec no longer fails when earlier tests leave queued jobs
status: approved
idea: I-150
branch: card/S2F-186-spot-seeder-spec-active-job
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
`spec/lib/starter_feed/spot_seeder_spec.rb:23` asserts `expect(GeocodeSpotJob).not_to have_been_enqueued`, but the describe lacks the `:active_job` tag that clears the test adapter's queue. In some orders (seed 48286), jobs enqueued by earlier tests are still queued and the assertion fails, turning any branch's CI gate red (hit PR 407; reproduced on main). Idea I-150 (catch-share thread).

## Acceptance criteria
1. The spec passes with `--seed 48286` over the order that failed, and still fails if the seeder really enqueues a GeocodeSpotJob.
   Verify: unit: spot_seeder_spec run with --seed 48286 over the reproducing file set; a temporary enqueue in the seeder makes it fail (not committed).

## Design decisions
- Add the existing `:active_job` metadata to the describe; use the repo's existing support, no new helper.
- No skips, retries or loosened assertions.

## History
- 2026-12-23 15:20Z orchestrator: created from I-150. Test flake that can block every PR's gate, so it is needed to get the open PRs out (Scott: no new work except what that needs).

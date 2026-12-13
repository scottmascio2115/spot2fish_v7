# Autonomous decisions log

One line per decision the feature loop made without Scott: the product judge's
picks and card approvals, merges, deploys, flag changes and rollbacks. Newest at
the bottom. Format:

`- <YYYY-MM-DD> <agent> <what> <id>: <decision> because <one line>; evidence: <files or links>`

- 2026-12-12 orchestrator pick I-005: picked because Scott chose 'fix' on the decision card (Sentry 7657357571; triager rated it P3); evidence: work/triage/2026-12-12.md
- 2026-12-12 orchestrator gate1 S2F-001: approved because Scott picked this fix himself; evidence: work/cards/S2F-001-signup-follows-job.md
- 2026-12-12 orchestrator review S2F-001: approved in round 2 because the Solid Queue spec finding was fixed and CI gate is green on 8c92126; evidence: PR 241
- 2026-12-13 orchestrator sentry-resolve: nothing resolved; 7657357571 (PR 241) soaking until 2026-12-13T09:26Z; evidence: bin/sentry-sync resolve
- 2026-12-13 orchestrator pick I-006: picked without gate 0 because Scott asked for these Sentry fixes (7896817350, 7896911376, 7896911416), untrusted-scan clean, fix scope has no new route/env/host/credential; cron check-in meaning stays unchanged in this card; evidence: work/triage/2026-12-13.md
- 2026-12-13 judge cards S2F-030: revise (score n/a, gate 1) because it has 10 criteria (cap 6) and declares hard_stop [] while editing docs/azure_cost_controls.md (a billing path in bin/risk-score) for new re-screen spend; split: 400 fix (transcode, permanent 4xx, diagnosable log) stays in the loop, the pre-fix re-screen + cost doc becomes a hard_stop [billing] card for Scott (cost judged acceptable: daily cap unchanged); evidence: work/cards/S2F-030-photo-moderation-azure-400.md, script/agent_loop/risk_score.rb, docs/azure_cost_controls.md, docs/untrusted_input.md, work/triage/2026-12-13.md
- 2026-12-13 orchestrator card S2F-030: sentry_issues narrowed to 7896817350 because the alarm and cron issues only clear once S2F-031 re-screens abandoned photos (one card per id); evidence: work/cards/S2F-031-rescreen-abandoned-photos.md

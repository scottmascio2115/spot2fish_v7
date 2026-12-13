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
- 2026-12-13 judge cards S2F-030: approve (score n/a, gate 1 round 2) because the billing re-screen and cost-doc edit are split out, 6 observable criteria with real spec paths, no new Azure calls (a 4xx costs 1 call per job instead of 5), no fail open, ImageMagick-in-CI checked first with needs_scott fallback; judge trimmed criterion 4's issue tag to 7896817350 to match sentry_issues; evidence: work/cards/S2F-030-photo-moderation-azure-400.md, app/jobs/moderate_photo_job.rb, app/models/photo_screening.rb, work/triage/2026-12-13.md
- 2026-12-13 judge cards S2F-031: needs_scott (hard_stop billing; recommend approve) because it is new one-time Azure spend (strategy never-list: any new Azure spend is needs-scott) and edits docs/azure_cost_controls.md; otherwise right: no schema/data change, at most 1 extra job per pre-cutoff abandoned photo (lifetime 20 calls), daily ceiling 240 unchanged, depends on S2F-030; minor: criterion 3's always-4xx example passes on main after S2F-030; evidence: work/cards/S2F-031-rescreen-abandoned-photos.md, app/services/photo_moderation_sweep.rb, script/agent_loop/risk_score.rb, work/strategy.md
- 2026-12-13 orchestrator release S2F-030: held at merge because the win-back thread froze main after PR 262's failed post-deploy gate and rollback (b0ac961 still on main); PR 267 held for the same reason; evidence: win-back thread note 07:29Z
- 2026-12-13 orchestrator qa S2F-030: pass on all 6 criteria locally, conditional on green CI after PR 267; QA's 14 extra edge-case specs (incl. portrait resize) left uncommitted at /tmp/qa030/qa-specs.patch because auto mode blocked the QA agent's commit; evidence: card QA section (c306740)
- 2026-12-13 orchestrator sentry-resolve 7657357571: resolved by bin/sentry-sync (PR 241, gate run 49028129685, 12h soak, quiet since); evidence: bin/sentry-sync resolve 09:40Z

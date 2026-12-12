# frozen_string_literal: true

# Public engineering page at /agentic-flow: how Spot2Fish is built and run by
# a multi-agent Claude Code workflow. The agent list and the scheduled runs
# are read from the repo (AgentCatalog, ScheduledRuns), so the page follows
# the agents and workflows that actually ship.
class AgenticFlowsController < BasePublicController
  # Gate scripts the loop relies on, shown when present in bin/.
  GATE_SCRIPTS = %w[verify risk-score migration-guard app-map changed-lines-coverage
                    tests-accompany-code mutation-test post-deploy-check sentry-sync release-watch].freeze
  # The scheduled run the page features at the top: the loop starting itself.
  AUTOPILOT_COMMAND = '/feature-loop brainstorm'

  def show
    cache_public 1.hour
    @agents = AgentCatalog.all
    @agent_runs = ScheduledRuns.agent_runs
    @autopilot = @agent_runs.find { |run| run.command == AUTOPILOT_COMMAND }
    @workflows = ScheduledRuns.workflows
    @stats = stats
  end

  private

  def stats
    root = Rails.root
    {
      agents: @agents.size,
      skills: root.glob('.claude/skills/*/SKILL.md').size,
      workflows: root.glob('.github/workflows/*.yml').size,
      gates: GATE_SCRIPTS.count { |name| root.join('bin', name).file? },
      specs: root.glob('{spec,e2e}/**/*{_spec.rb,.spec.ts,.test.js}').size
    }
  end
end

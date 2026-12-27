# frozen_string_literal: true

# Public engineering page at /agentic-flow: how Spot2Fish is built and run by
# a multi-agent Claude Code workflow. The agent list and the scheduled runs
# are read from the repo (AgentCatalog, ScheduledRuns), so the page follows
# the agents and workflows that actually ship.
#
# Views are counted like the blog's (BlogPageView, from a beacon the page
# sends), and the count prints in the hero from BlogPageView::PUBLIC_THRESHOLD.
class AgenticFlowsController < BasePublicController
  include CountsPageViews

  # The scheduled run the page features at the top: the loop starting itself.
  AUTOPILOT_COMMAND = '/feature-loop brainstorm'

  # The beacon carries no CSRF token; see BlogController.
  skip_forgery_protection only: :view

  def show
    cache_public 1.hour
    @agents = AgentCatalog.all
    @agent_runs = ScheduledRuns.agent_runs
    @autopilot = @agent_runs.find { |run| run.command == AUTOPILOT_COMMAND }
    @workflows = ScheduledRuns.workflows
    @stats = stats
    @view_total = BlogPageView.where(page: BlogPageView::AGENTIC_FLOW).count
  end

  # POST /agentic-flow/views
  def view
    count_page_view(BlogPageView::AGENTIC_FLOW)
  end

  private

  def stats
    root = Rails.root
    {
      agents: @agents.size,
      workflows: root.glob('.github/workflows/*.yml').size,
      specs: root.glob('{spec,e2e}/**/*{_spec.rb,.spec.ts,.test.js}').size
    }
  end
end

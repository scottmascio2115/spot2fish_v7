# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Agentic flow page', type: :request do
  describe 'GET /agentic-flow' do
    before { get agentic_flow_path }

    it 'renders publicly, without signing in' do
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('The loop, end to end')
      expect(response.body).to include("<link rel=\"canonical\" href=\"#{agentic_flow_url}\">")
    end

    it 'credits the author with a link to their profile' do
      expect(response.body).to include('Scott Mascio', 'Director of Software Engineering', AgenticFlowsHelper::LINKEDIN_URL)
    end

    it 'lists every agent defined in .claude/agents' do
      names = Rails.root.glob('.claude/agents/*.md').map { |path| path.basename('.md').to_s }

      expect(names).not_to be_empty
      names.each { |name| expect(response.body).to include("/.claude/agents/#{name}.md") }
    end

    it 'lists the scheduled agent runs and the scheduled CI workflows' do
      expect(response.body).to include('Sentry auto-fix', 'Wednesdays, 9:40 PM ET')
      expect(response.body).to include('Health digest', 'Mondays, 7:47 AM ET')
      expect(response.body).to include('Production smoke tests', 'Daily, 10:23 UTC')
    end

    it 'presents the post-deploy stage as live, not rolling out' do
      expect(response.body).to include('Merge is deploy, so deploy has to watch itself')
      expect(response.body).not_to match(/rolling out/i)
    end

    it 'features the scheduled autonomous feature run with its schedule and strategy goals' do
      expect(response.body).to include('id="autopilot"', 'Nobody presses go')
      expect(response.body).to include('Mondays, Wednesdays and Fridays, 1:53 AM ET', '/feature-loop brainstorm')
      expect(response.body).to include('5,000', '10,000', 'Reliability and polish', 'Standout features',
                                       'Marketing and SEO')
    end

    it 'shows the weekly market scan as an idea source in the loop and the scheduled run' do
      expect(response.body).to include('Six sources, plus failed releases',
                                       'market-scout <small>other fishing apps, their reviews, fishing news</small>')
      expect(response.body).to include('once a week: what other fishing apps offer, what their users complain about')
      expect(response.body).to include('Once a week the market scout first reads')
      expect(response.body).to include('Ideas · weekly', '/.claude/agents/market-scout.md')
    end

    it 'highlights that the loop builds with test-driven development' do
      expect(response.body).to include('id="tdd"', 'Test-driven, at every level')
      expect(response.body).to include('end-to-end', 'request specs', 'unit specs', 'red before green')
      expect(response.body).to include('failing tests first', 'builds it test-driven')
    end

    it 'tells the recent production wins, with the flag rollout live' do
      expect(response.body).to include('id="recent"', 'href="#recent"', 'One weekend in production')
      expect(response.body).to include('22 pull requests to production in one day', 'three batches of 2, 5 and 3')
      expect(response.body).to include('Sentry found a real bug', '/pull/266')
      expect(response.body).to include('A failed release, rolled back automatically overnight', '/pull/271')
      expect(response.body).to include('Feature flags that turn themselves on', 'shipped that night', 'No dead flags')
      expect(response.body).not_to include('Being built')
    end

    it 'leads with results: the outcome in the hero and the recent wins before the explanations' do
      expect(response.body).to include('In one day it shipped 22 pull requests to production', 'PRs shipped in one day')
      expect(response.body.index('id="recent"')).to be < response.body.index('id="autopilot"')
      expect(response.body).to include('A personal project, designed, built and operated by')
      expect(response.body).not_to include('id="case-study"', 'class="af-new"')
    end

    it 'says up front that no one starts the loop, and shows the first scheduled run' do
      expect(response.body).to include('class="af-autorun"', 'No one presses start.',
                                       'Mondays, Wednesdays and Fridays, 1:53 AM ET, the loop wakes')
      expect(response.body).to include('Its own schedule', 'The first scheduled run, Monday, December 14, 2026')
      expect(response.body).to include('never starting the work')
      expect(response.body).not_to match(/no human intervention/i)
    end

    it 'opens with the loop diagram, then alternates visual and text sections' do
      order = %w[loop recent deploy principles hard-stops autopilot sentry lessons gate-2 context agents schedule]
      positions = order.map { |id| response.body.index(%(id="#{id}")) }

      expect(positions).to all(be_present)
      expect(positions).to eq(positions.sort)
    end

    it 'leaves out environment values and internal hosts' do
      sensitive = [ENV.fetch('SENTRY_ORG', nil), ENV.fetch('SENTRY_PROJECT', nil), 'herokuapp.com',
                   'sentry.io/organizations']

      sensitive.compact_blank.each { |value| expect(response.body).not_to include(value) }
      expect(response.body).not_to match(/[\w.+-]+@(?!spot2fish)[\w-]+\.[a-z]{2,}/i)
    end
  end

  it 'is cacheable by browsers and shared caches' do
    original = BasePublicController.http_caching_enabled
    BasePublicController.http_caching_enabled = true
    get agentic_flow_path

    expect(response.headers['Cache-Control']).to include('public', 'max-age=3600')
  ensure
    BasePublicController.http_caching_enabled = original
  end
end

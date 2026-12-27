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

    it 'lists every agent defined in .claude/agents, except the ones left off on purpose' do
      names = Rails.root.glob('.claude/agents/*.md').map { |path| path.basename('.md').to_s }
      shown = names.select { |name| response.body.include?("/.claude/agents/#{name}.md") }

      expect(names).not_to be_empty
      expect(names - shown).to match_array(AgentCatalog::UNLISTED)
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

    it 'says the agents are tested too: their rules on every change, their behaviour after a prompt edit' do
      card = response.parsed_body.at_css('#principles #agent-specs')
      expect(card.at_css('h3').text).to eq('The agents have tests too')
      expect(card.text.squish).to include('on every pull request', 'planted problem', 'A script grades the answer',
                                          'only after its prompt changes')
      expect(card.css('a').pluck('href')).to include(a_string_ending_with('/docs/agent_specs.md'))
      expect(Rails.root.join('docs/agent_specs.md')).to exist
    end

    it 'counts the design principles it lists' do
      words = %w[zero one two three four five six seven eight nine ten]
      count = words[response.parsed_body.css('#principles .af-principle').size]
      expect(response.parsed_body.at_css('#principles .af-lede').text).to include("took #{count} rules")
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

  describe 'view counts' do
    let(:browser) { 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Safari/605.1.15' }
    let(:headers) { { 'User-Agent' => browser } }

    def seed_views(count)
      BlogPageView.insert_all(Array.new(count) do |i|
        { page: BlogPageView::AGENTIC_FLOW, viewed_on: Time.zone.today, visitor_digest: format('%064x', i),
          created_at: Time.current }
      end)
    end

    def shown_count
      get agentic_flow_path
      response.parsed_body.at_css('.af-hero__byline .af-views')&.text
    end

    it 'wires the beacon into the page' do
      get agentic_flow_path
      beacon = response.parsed_body.at_css('[data-controller="blog-view"]')
      expect(beacon['data-blog-view-url-value']).to eq(agentic_flow_views_path)
    end

    it 'counts a signed-out reader once a day, with no CSRF token' do
      2.times { post(agentic_flow_views_path, headers:) }

      expect(response).to have_http_status(:no_content)
      expect(BlogPageView.where(page: BlogPageView::AGENTIC_FLOW).count).to eq(1)
    end

    it 'does not count bots, admins or readers who ask not to be tracked' do
      post agentic_flow_views_path, headers: { 'User-Agent' => 'Googlebot/2.1' }
      post agentic_flow_views_path, headers: headers.merge('DNT' => '1')
      post agentic_flow_views_path, headers: headers.merge('Sec-GPC' => '1')
      sign_in create(:user, :admin)
      post(agentic_flow_views_path, headers:)

      expect(response).to have_http_status(:no_content)
      expect(BlogPageView.count).to eq(0)
    end

    it 'shows the count in the hero only from the threshold' do
      seed_views(BlogPageView::PUBLIC_THRESHOLD - 1 - BlogPageView::BEFORE_COUNTING[BlogPageView::AGENTIC_FLOW])
      expect(shown_count).to be_nil

      BlogPageView.delete_all
      seed_views(1_234)
      expect(shown_count).to eq('1,254 views')
    end

    it 'shares the per-address beacon throttle with the blog' do
      request = Rack::Attack::Request.new(Rack::MockRequest.env_for(agentic_flow_views_path, method: 'POST'))
      expect(Rack::Attack.blog_view_request?(request)).to be(true)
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

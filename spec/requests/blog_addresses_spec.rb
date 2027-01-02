# frozen_string_literal: true

require 'rails_helper'

# Google listed /blog/paths/ship-safely a day after it went live, and it
# answered 404 once the path was gone (Scott, 2026-12-27). A public blog address
# keeps working for good: it answers, or it sends the reader on.
RSpec.describe 'Blog addresses that were ever live' do
  # Never take one out. A page that is gone needs a redirect (BlogPath::MOVED).
  ever_live = {
    paths: %w[ai-agents-without-a-supercomputer run-a-team-of-ai-agents ship-safely tdd-and-testing],
    posts: %w[agents-out-of-each-others-way agents-write-github-checks how-i-built-my-ai-agent-workflow
              less-local-compute-for-ai-agents roll-back-first-debug-second
              tdd-everything-code-agents-blog-post tdd-everything-heroku-load-testing
              tdd-everything-ai-agent-instructions adversarial-agents]
  }

  career_change = %w[/blog/career-change /blog/career-change/weeks-8-11] +
                  (1..7).map { |week| "/blog/career-change/week-#{week}" }

  addresses = ever_live[:paths].map { |slug| "/blog/paths/#{slug}" } +
              ever_live[:posts].map { |slug| "/blog/#{slug}" } + career_change
  addresses.each do |address|
    it "#{address} still leads somewhere" do
      get address
      follow_redirect! if response.redirect?
      expect(response).to have_http_status(:ok)
    end
  end

  # So that removing or renaming one later fails above.
  it 'lists every path and post that is live now' do
    missing = { paths: BlogPath.published.map(&:slug) - ever_live[:paths],
                posts: BlogPost.published.map(&:slug) - ever_live[:posts] }
    expect(missing).to eq({ paths: [], posts: [] }), "Add to ever_live in #{__FILE__}: #{missing}"
  end

  it 'redirects only paths that are gone, each to one that is live' do
    expect(BlogPath::MOVED.keys & BlogPath.all.map(&:slug)).to eq([])
    expect(BlogPath::MOVED.values - BlogPath.published.map(&:slug)).to eq([])
  end

  it 'answers at every blog address the sitemap gives to search engines' do
    get '/sitemap.xml'
    listed = response.body.scan(%r{<loc>[^<]*?(/blog[^<]*)</loc>}).flatten
    expect(listed).to include('/blog', '/blog/paths/run-a-team-of-ai-agents')
    statuses = listed.index_with { |address| get(address) }
    expect(statuses.reject { |_, status| status == 200 }).to eq({})
  end

  it 'still answers 404 for a path that never was' do
    get '/blog/paths/never-was'
    expect(response).to have_http_status(:not_found)
  end

  it 'sends a path that is gone to the one its posts moved to, for good' do
    get '/blog/paths/ship-safely'
    expect(response).to have_http_status(:moved_permanently)
    expect(response).to redirect_to('/blog/paths/run-a-team-of-ai-agents')
  end

  it 'sends a path that waits for its posts to the blog, for now' do
    allow(BlogPath).to receive(:published).and_return([])
    get '/blog/paths/tdd-and-testing'
    expect(response).to have_http_status(:found)
    expect(response).to redirect_to('/blog#paths')
  end
end

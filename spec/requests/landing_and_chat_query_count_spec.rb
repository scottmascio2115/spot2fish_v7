# frozen_string_literal: true

require 'rails_helper'

# The landing page's headline counts and the Skipper chat's message list used
# to be asked for more than once per render. `count_queries` skips repeats that
# Rails' per-request query cache answers, so the landing examples count every
# time the page asks, cached or not.
RSpec.describe 'Landing page and Skipper chat: query counts', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  # Every statement the block asks for, including query-cache hits.
  def statements_asked(&)
    asked = []
    callback = ->(*, payload) { asked << payload[:sql] }
    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &)
    asked
  end

  # How often [anglers, spots, public spots] were counted.
  def headline_counts(statements)
    [
      /\ASELECT COUNT\(\*\) FROM "users"\z/,
      /\ASELECT COUNT\(\*\) FROM "spots"\z/,
      /\ASELECT COUNT\(\*\) FROM "spots" WHERE/ # Spot.publicly_listed
    ].map { |sql| statements.grep(sql).size }
  end

  describe 'the landing page' do
    it 'asks for each headline count once per render' do
      create(:spot, :public)
      get root_path # absorb one-off costs

      asked = statements_asked { get root_path }

      expect(response).to have_http_status(:ok)
      expect(headline_counts(asked)).to eq([1, 1, 1])
    end

    it 'prints live counts on the test null store' do
      create_list(:user, 2)
      create_list(:spot, 3)
      create_list(:spot, 4, :public)

      get root_path

      expect(response.body).to include('Trusted by <strong>2</strong> anglers')
      expect(response.body).to include('<strong>7</strong> spots saved')
      expect(response.body).to include('Explore 4 public fishing spots')
      expect(response.body.scan(%r{m3-stat-card__value">(\d+)</div>}).flatten).to eq(%w[2 7])

      create(:spot, :public)
      get root_path

      expect(response.body).to include('Explore 5 public fishing spots')
    end

    it 'prints them when a failed sign-up re-renders the page' do
      create_list(:spot, 2, :public)

      asked = statements_asked { post user_registration_path, params: { user: { email: 'not-an-email' } } }

      expect(response.body).to include('Explore 2 public fishing spots')
      expect(headline_counts(asked)).to eq([1, 1, 1])
    end

    context 'with a real cache store' do
      around do |example|
        original = Rails.cache
        Rails.cache = ActiveSupport::Cache::MemoryStore.new
        example.run
      ensure
        Rails.cache = original
      end

      it 'shares one set of counts between visitors for five minutes' do
        create_list(:spot, 2, :public)
        get root_path
        expect(response.body).to include('Explore 2 public fishing spots')

        create(:spot, :public)
        asked = statements_asked { get root_path }

        expect(headline_counts(asked)).to eq([0, 0, 0])
        expect(response.body).to include('Explore 2 public fishing spots')

        travel_to(LandingStats::TTL.from_now + 1.second) { get root_path }

        expect(response.body).to include('Explore 3 public fishing spots')
      end
    end
  end

  describe 'the Skipper chat page' do
    let(:user) { create(:user) }
    let(:chat) { user.chats.create! }

    before do
      chat.messages.create!(role: 'system', content: 'grounding')
      sign_in user
    end

    it "reads a signed-in angler's conversation with one statement" do
      chat.messages.create!(role: 'user', content: 'Where do the bass bite?')
      chat.messages.create!(role: 'assistant', content: 'Try the weed line at dawn.')
      get ai_fishing_guide_path # absorb one-off costs

      asked = statements_asked { get ai_fishing_guide_path }.grep(/FROM "messages"/)

      expect(response.body).to include('Where do the bass bite?', 'Try the weed line at dawn.')
      expect(response.body).not_to include('Ahoy!')
      expect(asked.size).to eq(1)
    end

    it 'still greets an angler whose conversation has not started' do
      get ai_fishing_guide_path

      expect(response.body).to include('Ahoy!')
    end
  end
end

# frozen_string_literal: true

require 'rails_helper'

# WelcomeBackCard#welcome_back_card (S2F-021), through a minimal host that
# supplies what FeedController gives it: request, params, feed_type and
# current_user. The request-level behaviour (card markup, once per return,
# feed untouched) is in spec/requests/feed_welcome_back_spec.rb; this pins the
# guards themselves.
RSpec.describe WelcomeBackCard do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 12, 13, 12) }

  let(:host_class) do
    Class.new do
      include WelcomeBackCard

      attr_reader :request, :params, :feed_type, :current_user

      def initialize(current_user:, format: :html, params: {}, feed_type: 'all')
        @current_user = current_user
        @request = Struct.new(:format).new(Mime[format])
        @params = ActionController::Parameters.new(params)
        @feed_type = feed_type
      end

      def card = welcome_back_card
    end
  end

  # No catch or saved spot since signing up a year ago: past the 30-day lapse.
  let(:returning) { create(:user, created_at: now - 1.year) }

  around { |example| travel_to(now) { example.run } }

  def card_for(user, **)
    host_class.new(current_user: user, **).card
  end

  def flag_off_for(user)
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:welcome_back, user).and_return(false)
  end

  it 'keeps welcome_back_card private, as the feed controller expects' do
    expect(described_class.private_instance_methods).to include(:welcome_back_card)
  end

  context 'with an eligible angler on a fresh HTML load of the All feed' do
    it 'returns the WelcomeBack for the viewer and records the welcome at the current time' do
      result = card_for(returning)

      expect(result).to be_a(WelcomeBack)
      expect(result.user).to eq(returning)
      expect(returning.reload.welcome_back_seen_at).to eq(now)
    end

    it 'returns nil on the next load, since this return was already welcomed' do
      card_for(returning)

      expect(card_for(returning.reload)).to be_nil
    end
  end

  it 'returns nil and records nothing for an angler active in the last 30 days' do
    active = create(:user, created_at: now - 1.year)
    create(:catch, :spotless, user: active, created_at: now - 5.days, caught_at: now - 5.days)

    expect(card_for(active)).to be_nil
    expect(active.reload.welcome_back_seen_at).to be_nil
  end

  it 'returns nil without building WelcomeBack while the welcome_back flag is off for the viewer' do
    flag_off_for(returning)
    allow(WelcomeBack).to receive(:new).and_call_original

    expect(card_for(returning)).to be_nil
    expect(WelcomeBack).not_to have_received(:new)
    expect(returning.reload.welcome_back_seen_at).to be_nil
  end

  it 'still shows the card to other anglers while the flag is off for one viewer' do
    flag_off_for(create(:user))

    expect(card_for(returning)).to be_a(WelcomeBack)
  end

  {
    'a non-HTML request' => { format: :json },
    # Mime turbo_stream counts as html? (its type contains "html"), and
    # page_unless_paging turns a page-less turbo-stream GET into HTML, so the
    # infinite-scroll stream is held back by its page param.
    'an infinite-scroll turbo-stream page' => { format: :turbo_stream, params: { page: '2' } },
    'an infinite-scroll page request' => { params: { page: '2' } },
    'a filtered view' => { feed_type: 'catches' }
  }.each do |label, request_attrs|
    it "returns nil and does not record the welcome for #{label}" do
      allow(WelcomeBack).to receive(:new).and_call_original

      expect(card_for(returning, **request_attrs)).to be_nil
      expect(WelcomeBack).not_to have_received(:new)
      expect(returning.reload.welcome_back_seen_at).to be_nil
    end
  end

  it 'treats a blank page param as a fresh load' do
    expect(card_for(returning, params: { page: '' })).to be_a(WelcomeBack)
  end
end

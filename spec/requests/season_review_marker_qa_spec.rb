# frozen_string_literal: true

require 'rails_helper'

# QA's own checks of S2F-241 (season_review_seen_at and the season page's
# logged_via marker), beside season_reviews_spec.rb and catches_spec.rb: who is
# never recorded, what a browser really sends, and the panel against plain SQL.
RSpec.describe 'Season review marker', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.utc(2026, 12, 30, 12) }
  let(:user) { create(:user) }
  let(:fish) { create(:fish) }
  let(:catch_fields) { { fish_id: fish.id, caught_at: '2026-12-30T10:00' } }

  around { |example| travel_to(now) { example.run } }

  def save_from_season(**extra)
    post catches_path, params: { from: 'season_review', catch: catch_fields }.deep_merge(extra)
  end

  def markers = Catch.where(user: user).order(:id).pluck(:logged_via)

  def openers = User.where.not(season_review_seen_at: nil)

  def panel
    get admin_root_path
    response.parsed_body.css('#season-review .admin-metric__value').map { |value| value.text.strip }
  end

  it 'records and saves nothing for a visitor who is signed out' do
    get season_review_path(2026)
    expect(response).to redirect_to(new_user_session_path)

    expect { save_from_season }.not_to change(Catch, :count)
    expect(response).to redirect_to(new_user_session_path)
    expect(openers).to be_empty
  end

  it 'records nothing for an angler who is stopped at the terms' do
    # Acceptance is validated on create, so it is withdrawn afterwards.
    user.update_column(:agreed_to_terms, false)
    sign_in user
    get season_review_path(2026)

    expect(response).to have_http_status(:redirect)
    expect(openers).to be_empty
  end

  it 'records an angler whose posting is suspended, who gets no log button of any kind' do
    3.times { create(:report, reportable: create(:post, user: user)) }
    sign_in user
    get season_review_path(2026)

    expect(response.parsed_body.css('#season_review').size).to eq(1)
    expect(response.parsed_body.css('#season_review a[href*="/catches/new"]')).to be_empty
    expect(openers).to eq([user])
  end

  it 'marks the catch when the form is sent the way Turbo sends it' do
    sign_in user
    post catches_path, params: { from: 'season_review', catch: catch_fields },
                       headers: { 'Accept' => 'text/vnd.turbo-stream.html, text/html' }

    expect(markers).to eq(['season_review'])
  end

  it 'counts a form sent twice with one client_uuid once' do
    sign_in user
    2.times { save_from_season(client_uuid: '8b0c7a9e-3f52-4a3e-9d3b-0b7d1c1f2a34') }

    expect(markers).to eq(['season_review'])
  end

  it 'never takes the marker from the catch fields' do
    sign_in user
    post catches_path, params: { catch: catch_fields.merge(logged_via: 'season_review', from: 'season_review') }

    expect(markers).to eq([nil])
  end

  it 'at the admins stage marks the catch of an admin, not of a member' do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('FEATURE_SEASON_REVIEW', anything).and_return('admins')
    sign_in user
    save_from_season
    expect(markers).to eq([nil])

    user.update_columns(admin: true)
    save_from_season
    expect(markers).to eq([nil, 'season_review'])
  end

  # Figures kept from before the flag went off stay on the panel until they
  # leave the window; nothing new is added to them.
  it 'adds nothing to the panel once season_review is off' do
    sign_in create(:user, :admin)
    create(:user).update_columns(season_review_seen_at: now - 1.day)
    before = panel
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:season_review, anything).and_return(false)
    sign_in user
    get season_review_path(2026)
    save_from_season
    sign_in create(:user, :admin)

    expect(before).to eq(%w[1 0 0 0%])
    expect(panel).to eq(before)
  end
end

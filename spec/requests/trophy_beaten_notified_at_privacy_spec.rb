# frozen_string_literal: true

require 'rails_helper'

# S2F-032/033 privacy: users.trophy_beaten_notified_at (when an angler was last
# told their record was beaten) is internal. It never shows on a profile, the
# profile editor, the Trophy Case or any JSON a page answers with.
RSpec.describe 'trophy_beaten_notified_at stays internal', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  around { |example| travel_to(Time.zone.local(2026, 11, 3, 12, 0, 0)) { example.run } }

  let(:notified_at) { Time.zone.local(2026, 11, 2, 7, 41, 29) }
  let(:fish) { create(:fish) }
  let(:holder) { create(:user, trophy_beaten_notified_at: notified_at) }
  let(:viewer) { create(:user) }
  let!(:previous_catch) { create(:catch, :public, :with_photo, user: holder, fish: fish, length: 20, weight: nil) }
  let(:trophy) { Trophy.find_by!(fish: fish, category: :length) }

  # The column name and every way the time could be written.
  let(:forms) do
    ['notified', notified_at.iso8601, notified_at.to_s, notified_at.to_i.to_s, notified_at.strftime('%-d %b'),
     notified_at.strftime('%B %-d'), notified_at.strftime('%H:%M')]
  end

  def expect_no_notified_at(body)
    forms.each { |form| expect(body).not_to include(form) }
  end

  it 'never shows on a profile, the editor, the Trophy Case or in JSON' do
    create(:catch, :public, :with_photo, user: viewer, fish: fish, length: 30, weight: nil)
    expect(trophy.catch.user).to eq(viewer)

    { viewer => [profile_path(holder), trophies_path, trophy_path(trophy)],
      holder => [profile_path(holder), edit_my_profile_path, trophies_path, profiles_path] }.each do |member, paths|
      sign_in member
      paths.each do |path|
        get path
        expect(response).to have_http_status(:ok), path
        expect_no_notified_at(response.body)
      end
      sign_out member
    end

    sign_in viewer
    json_paths = [profile_path(holder, format: :json), trophies_path(format: :json),
                  trophy_path(trophy, format: :json)]
    json_paths.each do |path|
      get path
      # No page answers JSON: Rails refuses the format (406 in production).
      expect(response).to have_http_status(:not_acceptable), path
      expect(response.media_type).not_to eq('application/json'), path
    end
  end
end

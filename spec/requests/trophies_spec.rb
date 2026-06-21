# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Trophies', type: :request do
  let(:viewer) { create(:user) }

  before { sign_in viewer }

  # A trophy is born from an eligible catch (photo + measurement). Awarding runs
  # automatically via Catch's after_save hook.
  def award_trophy(fish:, spot:, length: 25.0)
    create(:catch, :with_photo, fish: fish, spot: spot, length: length, weight: nil)
    Trophy.find_by!(fish: fish, category: :length)
  end

  describe 'GET /trophies' do
    it 'renders the record holder with its photo and value' do
      fish = create(:fish, name: 'Largemouth Bass')
      spot = create(:spot, name: 'North Pier', visibility: :public_spot)
      award_trophy(fish: fish, spot: spot, length: 27.5)

      get trophies_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Largemouth Bass')
      expect(response.body).to include('27.5')
      expect(response.body).to include('m3-trophy-card__photo')
    end

    it 'shows a public spot but redacts a private spot (DESIGN DECISION 3)' do
      fish = create(:fish)
      private_spot = create(:spot, name: 'Secret Honey Hole', visibility: :private_spot)
      award_trophy(fish: fish, spot: private_spot)

      get trophies_path

      expect(response.body).to include('Private spot')
      expect(response.body).not_to include('Secret Honey Hole')
    end

    it 'hides trophies that are under review' do
      fish = create(:fish, name: 'Walleye')
      trophy = award_trophy(fish: fish, spot: create(:spot, visibility: :public_spot))
      create(:report, reportable: trophy)

      get trophies_path

      expect(response.body).not_to include('Walleye')
    end
  end

  describe 'GET /trophies/:id' do
    it 'renders the trophy and its comment thread' do
      fish = create(:fish, name: 'Tarpon')
      trophy = award_trophy(fish: fish, spot: create(:spot, visibility: :public_spot))
      create(:comment, commentable: trophy, body: 'Absolute unit of a fish!')

      get trophy_path(trophy)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Tarpon')
      expect(response.body).to include('Absolute unit of a fish!')
    end
  end

  describe 'commenting on a trophy (item 5)' do
    it 'creates a comment on the trophy' do
      trophy = award_trophy(fish: create(:fish), spot: create(:spot, visibility: :public_spot))

      expect do
        post trophy_comments_path(trophy), params: { comment: { body: 'New PB!' } }
      end.to change { trophy.comments.count }.by(1)
    end
  end

  describe 'reporting a trophy (item 6)' do
    it 'files a report and pulls the trophy into the review workflow' do
      trophy = award_trophy(fish: create(:fish), spot: create(:spot, visibility: :public_spot))

      expect do
        post reports_path, params: { reportable_type: 'Trophy', reportable_id: trophy.id, reason: 'Spam' }
      end.to change(Report, :count).by(1)

      expect(Report.last.reportable).to eq(trophy)
      expect(trophy.reload).to be_under_review
      expect(Trophy.not_under_review).not_to include(trophy)
    end
  end
end

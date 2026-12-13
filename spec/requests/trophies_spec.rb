# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Trophies', type: :request do
  let(:viewer) { create(:user) }

  before { sign_in viewer }

  # A trophy is born from an eligible catch (photo + measurement). Awarding runs
  # automatically via Catch's after_save hook. Only a public catch is eligible.
  def award_trophy(fish:, spot:, length: 25.0)
    create(:catch, :public, :with_photo, fish: fish, spot: spot, length: length, weight: nil)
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

  describe 'a trophy whose winning catch is under review' do
    let(:fish) { create(:fish, name: 'Snook') }
    let(:trophy) { award_trophy(fish: fish, spot: create(:spot, visibility: :public_spot)) }

    before { create(:report, reportable: trophy.catch) }

    it 'is hidden from the trophy case' do
      get trophies_path

      expect(response.body).not_to include('Snook')
    end

    it 'counts as under review everywhere trophies are scoped' do
      expect(trophy.reload).to be_under_review
      expect(Trophy.not_under_review).not_to include(trophy)
    end

    it 'comes back once the report on the catch is dismissed' do
      trophy.catch.reports.update_all(status: Report.statuses[:dismissed])

      expect(Trophy.not_under_review).to include(trophy)
    end
  end

  describe 'GET /trophies/:id for a trophy under review' do
    let(:angler) { create(:user) }
    let(:trophy) do
      create(:catch, :public, :with_photo, user: angler, fish: create(:fish, name: 'Redfish'),
                                           length: 30.0, weight: nil)
      Trophy.last
    end

    before { create(:report, reportable: trophy) }

    it 'sends other anglers back to the trophy case' do
      get trophy_path(trophy)

      expect(response).to redirect_to(trophies_path)
      expect(flash[:alert]).to eq('That trophy is under review.')
    end

    it 'hides it when only the winning catch was reported' do
      trophy.reports.destroy_all
      create(:report, reportable: trophy.catch)

      get trophy_path(trophy)

      expect(response).to redirect_to(trophies_path)
    end

    it 'still shows it to the angler who holds it' do
      sign_in angler

      get trophy_path(trophy)

      expect(response).to have_http_status(:ok)
    end

    it 'still shows it to an admin' do
      sign_in create(:user, :admin)

      get trophy_path(trophy)

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'private catches' do
    let(:owner) { create(:user) }
    let(:fish) { create(:fish, name: 'Secretfish') }

    it 'never puts a private catch in the trophy case' do
      create(:catch, :with_photo, user: owner, fish: fish, public: false)

      get trophies_path

      expect(response.body).not_to include('Secretfish')
      expect(Trophy.where(fish: fish)).to be_empty
    end

    it 'takes the trophy off the case as soon as the owner makes the catch private' do
      catch = create(:catch, :public, :with_photo, user: owner, fish: fish)
      get trophies_path
      expect(response.body).to include('Secretfish')

      sign_in owner
      patch catch_path(catch), params: { catch: { public: '0' } }
      sign_in viewer
      get trophies_path

      expect(response.body).not_to include('Secretfish')
    end

    it 'hands the trophy to the next public catch when the holder goes private' do
      catch = create(:catch, :public, :with_photo, user: owner, fish: fish, length: 30, weight: nil)
      runner_up = create(:catch, :public, :with_photo, fish: fish, length: 20, weight: nil)

      sign_in owner
      patch catch_path(catch), params: { catch: { public: '0' } }

      expect(Trophy.find_by!(fish: fish, category: :length).catch).to eq(runner_up)
    end

    it 'enters the catch once the owner shares it' do
      catch = create(:catch, :with_photo, user: owner, fish: fish, public: false)

      sign_in owner
      patch catch_path(catch), params: { catch: { public: '1' } }
      sign_in viewer
      get trophies_path

      expect(response.body).to include('Secretfish')
    end

    # A row from before private catches were excluded (or left by a write that
    # skips callbacks): the read side must hide it without waiting for the
    # trophies:reevaluate_private repair task.
    context 'with a leftover trophy still attached to a private catch' do
      let!(:trophy) do
        catch = create(:catch, :public, :with_photo, user: owner, fish: fish, length: 30, weight: nil)
        catch.update_column(:public, false)
        catch.trophies.first
      end

      it 'is absent from the trophy case' do
        get trophies_path

        expect(response.body).not_to include('Secretfish')
      end

      it 'sends other anglers away from its page without showing it' do
        get trophy_path(trophy)

        expect(response).to redirect_to(spots_path)
        expect(flash[:alert]).to eq('Record not found')
      end

      it 'does not show it to an admin either, exactly like the private catch itself' do
        sign_in create(:user, :admin)

        get trophy_path(trophy)

        expect(response).to redirect_to(spots_path)
        expect(flash[:alert]).to eq('Record not found')
      end

      it 'still opens for the angler whose catch it is' do
        sign_in owner

        get trophy_path(trophy)

        expect(response).to have_http_status(:ok)
      end

      it 'cannot be liked, commented on or reported by another angler' do
        post likes_path, params: { likeable_type: 'Trophy', likeable_id: trophy.id }
        post trophy_comments_path(trophy), params: { comment: { body: 'Nice' } }
        post reports_path, params: { reportable_type: 'Trophy', reportable_id: trophy.id }

        expect(trophy.likes.count).to eq(0)
        expect(trophy.comments.count).to eq(0)
        expect(trophy.reports.count).to eq(0)
      end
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

  # The real save path (S2F-032): the challenger logs the catch through the
  # form with an uploaded photo, not a factory, and the notice is queued only
  # once that request's save commits.
  describe 'beating a record by logging a catch (S2F-032)' do
    include ActiveSupport::Testing::TimeHelpers

    let(:fish) { create(:fish) }
    let(:holder_angler) { create(:user, id: User.maximum(:id).to_i + 100_000) }
    let!(:previous_catch) do
      create(:catch, :public, :with_photo, user: holder_angler, fish: fish, length: 20, weight: nil)
    end

    around { |example| freeze_time { example.run } }

    def log_catch(length:, caught_at: 1.hour.ago.strftime('%Y-%m-%dT%H:%M'))
      post catches_path, params: { catch: { fish_id: fish.id, length: length, public: '1', caught_at: caught_at,
                                            photo: fixture_file_upload('sample.png', 'image/png') } }
    end

    it 'queues one notice for the previous holder, 15 minutes out' do
      trophy = Trophy.find_by!(fish: fish, category: :length)

      expect { log_catch(length: 25) }
        .to have_enqueued_job(TrophyBeatenNoticeJob).with(trophy.id, previous_catch.id).at(15.minutes.from_now).once
      expect(response).to redirect_to(catches_path)
      expect(trophy.reload.catch.user).to eq(viewer)
    end

    it 'queues nothing for a catch that only ties the record or fails to save' do
      expect { log_catch(length: 20) }.not_to have_enqueued_job(TrophyBeatenNoticeJob)
      expect { log_catch(length: 30, caught_at: '') }.not_to have_enqueued_job(TrophyBeatenNoticeJob)
      expect(response).to have_http_status(:unprocessable_content)
      expect(Trophy.find_by!(fish: fish, category: :length).catch).to eq(previous_catch)
    end

    it 'queues nothing when the previous holder has blocked the angler logging the catch' do
      Block.create!(blocker: holder_angler, blocked: viewer)

      expect { log_catch(length: 25) }.not_to have_enqueued_job(TrophyBeatenNoticeJob)
      expect(Trophy.find_by!(fish: fish, category: :length).catch.user).to eq(viewer)
    end
  end
end

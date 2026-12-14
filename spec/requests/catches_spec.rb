# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Catches', type: :request do
  let(:user) { create(:user) }
  let(:fish) { create(:fish, name: 'Largemouth Bass') }
  let(:spot) { create(:spot, users: [user], name: 'Secret Lake') }

  describe 'authentication guard' do
    it 'redirects a guest to sign in' do
      get catches_path
      expect(response).to redirect_to(new_user_session_path)
    end
  end

  context 'when signed in' do
    before { sign_in user }

    describe 'GET /catches' do
      it 'lists only the current user catches' do
        create(:catch, user: user, fish: fish, spot: spot)
        create(:catch, user: create(:user))

        get catches_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Largemouth Bass')
      end
    end

    describe 'GET /catches/new' do
      it 'renders the log-a-catch form' do
        spot
        fish
        get new_catch_path
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Log a Catch')
      end

      it 'tells anglers a photo is required for Trophy Case eligibility' do
        spot
        fish
        get new_catch_path
        expect(response.body).to match(/only catches with a photo/i)
        expect(response.body).to include('m3-catch-form__trophy-hint')
      end
    end

    describe 'GET /catches/:id/edit' do
      it 'renders the edit form for an owned catch' do
        catch = create(:catch, user: user, fish: fish, spot: spot)
        get edit_catch_path(catch)
        expect(response).to have_http_status(:ok)
      end
    end

    describe 'POST /catches' do
      let(:valid_params) do
        { catch: { fish_id: fish.id, spot_id: spot.id, weight: '3.2', length: '15',
                   bait_used: 'Crankbait', caught_at: 1.day.ago.strftime('%Y-%m-%dT%H:%M') } }
      end

      it 'logs a catch and redirects to the index' do
        expect { post catches_path, params: valid_params }.to change(user.catches, :count).by(1)
        expect(response).to redirect_to(catches_path)
      end

      it 'ignores a logged_via param on create' do
        expect do
          post catches_path, params: { catch: valid_params[:catch].merge(logged_via: 'bite_mode') }
        end.to change(user.catches, :count).by(1)
        expect(user.catches.sole.logged_via).to be_nil
      end

      it 'logs the catch spot-less rather than at a spot the user does not own' do
        others_spot = create(:spot, users: [create(:user)])

        expect do
          post catches_path, params: { catch: { fish_id: fish.id, spot_id: others_spot.id,
                                                caught_at: 1.day.ago.strftime('%Y-%m-%dT%H:%M') } }
        end.to change(user.catches, :count).by(1)
        expect(user.catches.last.spot).to be_nil
      end

      it 'logs a catch with no spot when spot_id is omitted' do
        expect do
          post catches_path, params: { catch: { fish_id: fish.id,
                                                caught_at: 1.day.ago.strftime('%Y-%m-%dT%H:%M') } }
        end.to change(user.catches, :count).by(1)
        expect(user.catches.last.spot).to be_nil
        expect(response).to redirect_to(catches_path)
      end

      it 'logs a catch with no spot when spot_id is blank' do
        expect do
          post catches_path, params: { catch: { fish_id: fish.id, spot_id: '',
                                                caught_at: 1.day.ago.strftime('%Y-%m-%dT%H:%M') } }
        end.to change(user.catches, :count).by(1)
        expect(user.catches.last.spot).to be_nil
      end

      it 'rejects a catch without a caught_at' do
        post catches_path, params: { catch: { fish_id: fish.id, spot_id: spot.id, caught_at: '' } }
        expect(response).to have_http_status(:unprocessable_content)
      end

      it 'enqueues photo moderation when a catch is logged with a photo', :photo_moderation do
        params = valid_params.deep_merge(catch: { photo: fixture_file_upload('sample.png', 'image/png') })

        post catches_path, params: params

        expect(ModeratePhotoJob).to have_been_enqueued.with('Catch', user.catches.last.id, 'photo')
      end

      it 'does not enqueue photo moderation for a photoless catch', :photo_moderation do
        post catches_path, params: valid_params
        expect(ModeratePhotoJob).not_to have_been_enqueued
      end
    end

    describe 'PATCH /catches/:id' do
      it 'updates the catch' do
        catch = create(:catch, user: user, fish: fish, spot: spot, notes: 'old')
        patch catch_path(catch), params: { catch: { notes: 'new notes' } }

        expect(response).to redirect_to(catches_path)
        expect(catch.reload.notes).to eq('new notes')
      end

      it 'does not update another angler\'s catch' do
        catch = create(:catch, user: create(:user), notes: 'original')
        patch catch_path(catch), params: { catch: { notes: 'hijack' } }

        expect(response).to redirect_to(spots_path)
        expect(catch.reload.notes).to eq('original')
      end

      it 'clears the spot when spot_id is blanked' do
        catch = create(:catch, user: user, fish: fish, spot: spot)
        patch catch_path(catch), params: { catch: { spot_id: '' } }

        expect(response).to redirect_to(catches_path)
        expect(catch.reload.spot).to be_nil
      end

      # S2F-040 QA: the form can neither clear nor forge the bite-mode marker.
      it 'keeps logged_via on a bite-mode catch edited through the form' do
        catch = create(:catch, user: user, fish: fish, spot: spot, logged_via: 'bite_mode')
        patch catch_path(catch), params: { catch: { notes: 'edited', logged_via: '' } }

        expect(response).to redirect_to(catches_path)
        expect(catch.reload).to have_attributes(notes: 'edited', logged_via: 'bite_mode')
      end

      it 'ignores a logged_via param on update of a form catch' do
        catch = create(:catch, user: user, fish: fish, spot: spot)
        patch catch_path(catch), params: { catch: { notes: 'edited', logged_via: 'bite_mode' } }

        expect(response).to redirect_to(catches_path)
        expect(catch.reload).to have_attributes(notes: 'edited', logged_via: nil)
      end
    end

    describe 'DELETE /catches/:id' do
      it 'destroys the catch' do
        catch = create(:catch, user: user, fish: fish, spot: spot)
        expect { delete catch_path(catch) }.to change(Catch, :count).by(-1)
      end
    end

    describe 'GET /catches/:id (visibility)' do
      it 'hides another angler\'s private catch' do
        catch = create(:catch, user: create(:user))
        get catch_path(catch)
        expect(response).to redirect_to(spots_path)
        expect(flash[:alert]).to eq('Record not found')
      end

      it 'shows another angler\'s public catch' do
        catch = create(:catch, :public, user: create(:user), fish: fish)
        get catch_path(catch)
        expect(response).to have_http_status(:ok)
      end

      it 'hides an under-review public catch from a non-owner' do
        catch = create(:catch, :public, user: create(:user), fish: fish)
        create(:report, reportable: catch)

        get catch_path(catch)

        expect(response).to redirect_to(catches_path)
        follow_redirect!
        expect(response.body).to include('under review')
      end
    end

    describe 'moderation' do
      it 'blocks a suspended user from logging a catch' do
        3.times { create(:report, reportable: create(:post, user: user)) }

        expect do
          post catches_path, params: { catch: { fish_id: fish.id, spot_id: spot.id,
                                                caught_at: 1.day.ago.strftime('%Y-%m-%dT%H:%M') } }
        end.not_to change(Catch, :count)
        expect(response).to redirect_to(feed_path)
      end
    end
  end
end

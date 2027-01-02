# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Catch, type: :model do
  it 'maps to the catches table with the Catch model name' do
    expect(described_class.table_name).to eq('catches')
    expect(described_class.name).to eq('Catch')
  end

  it 'is valid with a user, spot, fish and caught_at' do
    expect(build(:catch)).to be_valid
  end

  it 'is valid without a spot (the spot association is optional)' do
    expect(build(:catch, :spotless)).to be_valid
  end

  it 'requires caught_at' do
    expect(build(:catch, caught_at: nil)).not_to be_valid
  end

  it 'rejects a non-positive weight or length' do
    expect(build(:catch, weight: 0)).not_to be_valid
    expect(build(:catch, length: -1)).not_to be_valid
  end

  it 'allows a blank weight and length' do
    expect(build(:catch, weight: nil, length: nil)).to be_valid
  end

  it 'defaults to private' do
    expect(create(:catch).public).to be(false)
  end

  describe 'logged_via (S2F-040)' do
    it 'logged_via is nil by default' do
      expect(create(:catch).reload.logged_via).to be_nil
    end

    it 'accepts bite_mode, spot_patterns, smart_form_kept, smart_form_changed and nil, and rejects any other value' do
      expect(Catch::LOGGED_VIA)
        .to eq(%w[bite_mode spot_patterns season_review my_baits smart_form_kept smart_form_changed])
      expect(build(:catch, logged_via: 'bite_mode')).to be_valid
      expect(build(:catch, logged_via: 'spot_patterns')).to be_valid
      expect(build(:catch, logged_via: 'smart_form_kept')).to be_valid
      expect(build(:catch, logged_via: 'smart_form_changed')).to be_valid
      expect(build(:catch, logged_via: 'smart_form')).not_to be_valid
      expect(build(:catch, logged_via: 'spots_list')).not_to be_valid
      expect(build(:catch, logged_via: nil)).to be_valid
      expect(build(:catch, logged_via: 'skipper')).not_to be_valid
      expect(build(:catch, logged_via: '')).not_to be_valid
    end

    it 'accepts season_review as logged_via' do
      expect(build(:catch, logged_via: 'season_review')).to be_valid
      expect(build(:catch, logged_via: 'season')).not_to be_valid
    end

    it 'accepts my_baits as logged_via' do
      expect(build(:catch, logged_via: 'my_baits')).to be_valid
      expect(build(:catch, logged_via: 'baits')).not_to be_valid
    end
  end

  describe '.visible_to' do
    it 'includes the viewer\'s own catches and anyone\'s public catches, not others\' private ones' do
      viewer = create(:user)
      own = create(:catch, user: viewer)
      public_other = create(:catch, :public)
      private_other = create(:catch)

      result = described_class.visible_to(viewer)

      expect(result).to include(own, public_other)
      expect(result).not_to include(private_other)
    end
  end

  describe '#viewable_by?' do
    it 'is true for the owner and for anyone when public' do
      owner = create(:user)
      catch = create(:catch, user: owner)

      expect(catch.viewable_by?(owner)).to be(true)
      expect(catch.viewable_by?(create(:user))).to be(false)

      catch.update!(public: true)
      expect(catch.viewable_by?(create(:user))).to be(true)
      expect(catch.viewable_by?(nil)).to be(true)
    end
  end

  describe 'Reportable' do
    it 'is hidden from .not_under_review while a report is pending' do
      clean = create(:catch)
      reported = create(:catch)
      report = create(:report, reportable: reported)

      expect(described_class.not_under_review).to contain_exactly(clean)

      report.dismissed!
      expect(described_class.not_under_review).to contain_exactly(clean, reported)
    end
  end

  it 'can be liked via the polymorphic association' do
    catch = create(:catch)
    create(:like, likeable: catch)
    expect(catch.likes.count).to eq(1)
    expect(catch.likes.first.likeable_type).to eq('Catch')
  end

  it 'can attach a photo' do
    catch = create(:catch)
    catch.photo.attach(io: StringIO.new('img'), filename: 'lunker.png', content_type: 'image/png')
    expect(catch.photo).to be_attached
  end

  describe 'dependent destruction' do
    it 'is destroyed when its owner is destroyed' do
      catch = create(:catch)
      expect { catch.user.destroy }.to change(described_class, :count).by(-1)
    end

    # S2F-130: a deleted catch leaves no trophy row or like behind.
    it 'destroys its trophies and likes when it is destroyed' do
      catch = create(:catch, :public, :with_photo, length: 30, weight: 5)
      create(:like, likeable: catch)
      expect(Trophy.where(catch: catch).count).to eq(2)

      expect { catch.destroy }.to change(Trophy, :count).by(-2).and change(Like, :count).by(-1)
      expect(Trophy.where(catch_id: catch.id)).to be_empty
      expect(Like.where(likeable_type: 'Catch', likeable_id: catch.id)).to be_empty
    end

    it 'survives when its spot is destroyed, with its spot_id nullified' do
      catch = create(:catch)
      expect { catch.spot.destroy }.not_to change(described_class, :count)
      expect(catch.reload.spot_id).to be_nil
    end
  end

  describe 'species association and measurement units' do
    it 'belongs to a fish (the species it competes as in the trophy case)' do
      fish = create(:fish)
      expect(create(:catch, fish: fish).fish).to eq(fish)
    end

    it 'documents imperial measurement units (inches / pounds)' do
      expect(described_class::LENGTH_UNIT).to eq('in')
      expect(described_class::WEIGHT_UNIT).to eq('lb')
    end
  end

  describe '#viewable_by? for a signed-out visitor' do
    it 'is false for a private catch' do
      expect(create(:catch).viewable_by?(nil)).to be(false)
    end
  end

  describe 'the uuid the phone gave it (S2F-205)' do
    let(:uuid) { '0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11' }

    it 'remembers its uuid when destroyed, but not when its angler is' do
      deleted = create(:catch, client_uuid: uuid)
      with_account = create(:catch, client_uuid: SecureRandom.uuid)
      allow(ClientCatch).to receive(:remember_deleted).and_call_original

      deleted.destroy!
      expect(DeletedCatchUuid.pluck(:user_id, :client_uuid)).to eq([[deleted.user_id, uuid]])

      with_account.user.destroy!
      expect(described_class.exists?(with_account.id)).to be(false)
      expect(ClientCatch).to have_received(:remember_deleted).once
    end

    it 'remembers it in the delete itself: a delete that is rolled back remembers nothing' do
      kept = create(:catch, client_uuid: uuid)

      described_class.transaction(requires_new: true) do
        kept.destroy!
        expect(DeletedCatchUuid.count).to eq(1)
        raise ActiveRecord::Rollback
      end

      expect(described_class.exists?(kept.id)).to be(true)
      expect(DeletedCatchUuid.count).to eq(0)
    end

    it 'remembers nothing for a catch without one' do
      create(:catch).destroy!

      expect(DeletedCatchUuid.count).to eq(0)
    end

    it 'is remembered when its spot is deleted first and it is deleted later' do
      catch = create(:catch, client_uuid: uuid)
      catch.spot.destroy!
      expect(DeletedCatchUuid.count).to eq(0)

      catch.reload.destroy!
      expect(DeletedCatchUuid.count).to eq(1)
    end
  end

  # S2F-230: the zone "When?" was read in.
  describe 'the time zone' do
    let(:moment) { Time.utc(2026, 12, 27, 4, 14) }

    it 'local_caught_at is the time in the zone it was logged in' do
      expect(build(:catch, caught_at: moment, caught_at_zone: 'America/New_York').local_caught_at.to_s)
        .to eq('2026-12-26 23:14:00 -0500')
    end

    it 'local_caught_at without a zone is UTC' do
      Time.use_zone('America/New_York') do
        expect(build(:catch, caught_at: moment).local_caught_at.to_s).to eq('2026-12-27 04:14:00 UTC')
      end
      expect(build(:catch, caught_at: nil).local_caught_at).to be_nil
    end

    it 'drops a name that is no zone and keeps an old one under its current name, for every writer' do
      catch = create(:catch, caught_at_zone: 'Eastern Time (US & Canada)')
      expect(catch.reload.caught_at_zone).to be_nil

      catch.update!(caught_at_zone: 'America/Indianapolis')
      expect(catch.reload.caught_at_zone).to eq('America/Indiana/Indianapolis')
    end

    it 'inspect does not show it' do
      expect(build(:catch, caught_at_zone: 'America/New_York').inspect).not_to include('New_York')
    end
  end

  describe 'trophies after a save' do
    it 'hands the old species its trophy back to the next catch when a catch changes species' do
      bass = create(:fish)
      trout = create(:fish)
      winner = create(:catch, :public, :with_photo, fish: bass, length: 30)
      runner_up = create(:catch, :public, :with_photo, fish: bass, length: 20)
      expect(Trophy.find_by(fish: bass, category: :length).catch).to eq(winner)

      winner.update!(fish: trout)

      expect(Trophy.find_by(fish: bass, category: :length).catch).to eq(runner_up)
      expect(Trophy.find_by(fish: trout, category: :length).catch).to eq(winner)
    end

    # It passes itself, not its fish id, so the awarder knows which catch was
    # saved (only that catch can beat another angler's record, S2F-032).
    it 're-evaluates only its own species when the species did not change' do
      catch = create(:catch, :public, :with_photo, length: 30)
      allow(TrophyAwarder).to receive(:reevaluate_for).and_call_original

      catch.update!(notes: 'released')

      expect(TrophyAwarder).to have_received(:reevaluate_for).once
      expect(TrophyAwarder).to have_received(:reevaluate_for).with(catch)
    end
  end
end

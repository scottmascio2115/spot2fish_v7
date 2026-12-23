# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Trophy, type: :model do
  it 'is valid with a fish, catch and category' do
    expect(build(:trophy)).to be_valid
  end

  it 'exposes category as a length/weight enum' do
    expect(described_class.categories.keys).to contain_exactly('length', 'weight')
  end

  it 'enforces one trophy per (species, category)' do
    fish = create(:fish)
    create(:trophy, fish: fish, category: :length)
    expect(build(:trophy, fish: fish, category: :length)).not_to be_valid
  end

  it 'allows both a length and a weight trophy for the same species' do
    fish = create(:fish)
    create(:trophy, fish: fish, category: :length)
    expect(build(:trophy, fish: fish, category: :weight)).to be_valid
  end

  describe '#value and #unit' do
    it 'reads length and inches for a length trophy' do
      catch = create(:catch, length: 21.5, weight: 4.0)
      trophy = create(:trophy, category: :length, fish: catch.fish, catch: catch)
      expect(trophy.value).to eq(21.5)
      expect(trophy.unit).to eq(Catch::LENGTH_UNIT)
    end

    it 'reads weight and pounds for a weight trophy' do
      catch = create(:catch, length: 21.5, weight: 4.0)
      trophy = create(:trophy, category: :weight, fish: catch.fish, catch: catch)
      expect(trophy.value).to eq(4.0)
      expect(trophy.unit).to eq(Catch::WEIGHT_UNIT)
    end
  end

  describe '#public_spot?' do
    it 'is true when the winning catch sits on a public spot' do
      spot = create(:spot, visibility: :public_spot)
      catch = create(:catch, spot: spot)
      expect(create(:trophy, fish: catch.fish, catch: catch).public_spot?).to be(true)
    end

    it 'is false when the winning catch sits on a private spot' do
      spot = create(:spot, visibility: :private_spot)
      catch = create(:catch, spot: spot)
      expect(create(:trophy, fish: catch.fish, catch: catch).public_spot?).to be(false)
    end

    it 'is false when the winning catch sits on a public spot that is under review' do
      spot = create(:spot, visibility: :public_spot)
      catch = create(:catch, spot: spot)
      create(:report, reportable: spot)

      expect(create(:trophy, fish: catch.fish, catch: catch).public_spot?).to be(false)
    end

    it 'is true again once the report on the public spot is dismissed' do
      spot = create(:spot, visibility: :public_spot)
      catch = create(:catch, spot: spot)
      create(:report, reportable: spot, status: :dismissed)

      expect(create(:trophy, fish: catch.fish, catch: catch).public_spot?).to be(true)
    end

    it 'reads a preloaded reports list instead of querying' do
      spot = create(:spot, visibility: :public_spot)
      catch = create(:catch, spot: spot)
      trophy = create(:trophy, fish: catch.fish, catch: catch)
      create(:report, reportable: spot)
      loaded = described_class.includes(catch: { spot: :reports }).find(trophy.id)

      queries = []
      callback = ->(*, payload) { queries << payload[:sql] }
      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') do
        expect(loaded.public_spot?).to be(false)
      end
      expect(queries).to be_empty
    end

    it 'reads a preloaded list holding only a dismissed report as not under review' do
      spot = create(:spot, visibility: :public_spot)
      catch = create(:catch, spot: spot)
      trophy = create(:trophy, fish: catch.fish, catch: catch)
      create(:report, reportable: spot, status: :dismissed)
      loaded = described_class.includes(catch: { spot: :reports }).find(trophy.id)

      queries = []
      callback = ->(*, payload) { queries << payload[:sql] }
      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') do
        expect(loaded.public_spot?).to be(true)
      end
      expect(queries).to be_empty
    end

    it 'is false when the winning catch has no spot' do
      catch = create(:catch, :spotless)
      expect(create(:trophy, fish: catch.fish, catch: catch).public_spot?).to be(false)
    end
  end

  it 'is reportable (auto-hidden once flagged)' do
    trophy = create(:trophy)
    expect(described_class.include?(Reportable)).to be(true)
    create(:report, reportable: trophy)
    expect(described_class.not_under_review).not_to include(trophy)
  end

  it 'is commentable' do
    trophy = create(:trophy)
    comment = create(:comment, commentable: trophy)
    expect(trophy.comments).to include(comment)
  end

  it 'is likeable' do
    trophy = create(:trophy)
    like = create(:like, likeable: trophy)
    expect(trophy.likes).to include(like)
  end

  it 'destroys its likes when destroyed' do
    trophy = create(:trophy)
    create(:like, likeable: trophy)
    expect { trophy.destroy }.to change(Like, :count).by(-1)
  end

  describe 'visibility' do
    let(:trophy) { create(:trophy) }

    def hide_catch(trophy)
      trophy.catch.update_column(:public, false)
    end

    it 'is under review while the trophy or its winning catch has a pending report' do
      expect(trophy).not_to be_under_review

      report = create(:report, reportable: trophy)
      expect(trophy).to be_under_review
      report.dismissed!
      expect(trophy).not_to be_under_review
    end

    it 'is hidden, but kept, while its winning catch has a pending report' do
      winner = create(:catch, :public, :with_photo, length: 30)
      held = described_class.find_by!(catch: winner, category: :length)

      # An id no catch has, so the report cannot be matched by its own id.
      create(:report, id: winner.id + 10_000, reportable: winner)

      expect(described_class.exists?(held.id)).to be(true)
      expect(held).to be_under_review
      expect(described_class.not_under_review).not_to include(held)
    end

    it 'is hidden while the trophy itself has a pending report' do
      # An id no trophy has, so the report cannot be matched by its own id.
      create(:report, id: trophy.id + 10_000, reportable: trophy)

      expect(trophy).to be_under_review
      expect(described_class.not_under_review).not_to include(trophy)
    end

    it 'is not hidden by a pending report on some other record with the same id' do
      create(:report, reportable: create(:post, id: trophy.id + 20_000))
      create(:report, reportable: create(:post, id: trophy.id))
      create(:report, reportable: create(:post, id: trophy.catch_id)) if trophy.catch_id != trophy.id

      expect(described_class.not_under_review).to include(trophy)
      expect(trophy).not_to be_under_review
    end

    it 'lists a trophy only while its winning catch is public' do
      expect(described_class.visible).to include(trophy)

      hide_catch(trophy)

      expect(described_class.visible).not_to include(trophy)
      expect(described_class.held_by_public_catch).not_to include(trophy)
    end

    it 'is viewable by whoever may view the winning catch' do
      stranger = create(:user)
      expect(trophy.viewable_by?(stranger)).to be(true)

      hide_catch(trophy)

      expect(trophy.reload.viewable_by?(stranger)).to be(false)
      expect(trophy.viewable_by?(nil)).to be(false)
      expect(trophy.viewable_by?(trophy.catch.user)).to be(true)
    end
  end

  describe '#revoke!' do
    it 'removes the trophy, bars the catch from winning again and passes the record on' do
      fish = create(:fish)
      winner = create(:catch, :public, :with_photo, fish: fish, length: 30)
      runner_up = create(:catch, :public, :with_photo, fish: fish, length: 20)
      trophy = described_class.find_by!(fish: fish, category: :length)
      expect(trophy.catch).to eq(winner)

      trophy.revoke!

      expect(described_class.exists?(trophy.id)).to be(false)
      expect(winner.reload.trophy_revoked_at).to be_within(5.seconds).of(Time.current)
      expect(runner_up.reload.trophy_revoked_at).to be_nil
      expect(described_class.find_by!(fish: fish, category: :length).catch).to eq(runner_up)
    end
  end
end

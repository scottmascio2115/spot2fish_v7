# frozen_string_literal: true

require 'rails_helper'
require 'rake'

# When a catch save takes a Trophy Case record from another angler, the
# previous holder is queued one "your record was beaten" notice. Every other
# way a holder changes (privacy, moderation, revocation, deletion, the holder's
# own edits, re-runs) queues nothing.
RSpec.describe TrophyBeatenNotice do
  include ActiveSupport::Testing::TimeHelpers

  let(:fish) { create(:fish) }
  # Ids well clear of any catch id, so code that passed a Catch where a User
  # belongs (Block.between?, the flag) could not pass by coincidence.
  let(:holder_angler) { create(:user, id: User.maximum(:id).to_i + 100_000) }
  let(:challenger) { create(:user, id: User.maximum(:id).to_i + 200_000) }

  around { |example| freeze_time { example.run } }

  # A public catch with a photo competes; weight is left out unless asked for
  # so only the length trophy is in play.
  def catch_for(user, length: nil, weight: nil, created_at: 1.day.ago, species: fish)
    create(:catch, :public, :with_photo, user: user, fish: species, length: length, weight: weight,
                                         created_at: created_at)
  end

  def trophy(category = :length, species: fish)
    Trophy.find_by(fish: species, category: category)
  end

  def flag_off_for(user)
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:trophy_beaten_notice, user).and_return(false)
  end

  describe 'a real new record' do
    it 'queues one notice, 15 minutes out, for the previous holder when another angler\'s catch beats the record' do
      a_catch = catch_for(holder_angler, length: 20)

      expect { catch_for(challenger, length: 25) }
        .to have_enqueued_job(TrophyBeatenNoticeJob).with(trophy.id, a_catch.id).at(15.minutes.from_now).once
      expect(TrophyBeatenNoticeJob::DELAY).to eq(15.minutes)
      expect(trophy.catch.user).to eq(challenger)
    end

    it 'queues nothing when the save rolls back' do
      catch_for(holder_angler, length: 20)

      expect do
        ActiveRecord::Base.transaction do
          catch_for(challenger, length: 25)
          raise ActiveRecord::Rollback
        end
      end.not_to have_enqueued_job(TrophyBeatenNoticeJob)
      expect(trophy.catch.user).to eq(holder_angler)
    end

    it 'compares the measurement of the category that changed hands' do
      a_catch = catch_for(holder_angler, length: 30, weight: 5)

      expect { catch_for(challenger, length: 10, weight: 8) }
        .to have_enqueued_job(TrophyBeatenNoticeJob).with(trophy(:weight).id, a_catch.id).once
      expect(trophy(:length).catch).to eq(a_catch)
    end

    it 'queues a notice when an existing catch is edited past the record' do
      a_catch = catch_for(holder_angler, length: 20)
      b_catch = catch_for(challenger, length: 18)

      expect { b_catch.update!(length: 21) }
        .to have_enqueued_job(TrophyBeatenNoticeJob).with(trophy.id, a_catch.id).once
    end

    it 'checks the flag for the previous holder, not the challenger' do
      a_catch = catch_for(holder_angler, length: 20)
      flag_off_for(challenger)

      expect { catch_for(challenger, length: 25) }
        .to have_enqueued_job(TrophyBeatenNoticeJob).with(trophy.id, a_catch.id).once
    end
  end

  describe 'queues nothing when the holder changes without being outscored' do
    let!(:a_catch) { catch_for(holder_angler, length: 25, created_at: 2.days.ago) }
    let!(:b_catch) { catch_for(challenger, length: 20) }

    before { expect(trophy.catch).to eq(a_catch) }

    def expect_no_notice(&)
      expect(&).not_to have_enqueued_job(TrophyBeatenNoticeJob)
    end

    it 'when the holder\'s catch is made private' do
      expect_no_notice { a_catch.update!(public: false) }
      expect(trophy.catch).to eq(b_catch)
    end

    it 'when the holder\'s catch is reported (review starts)' do
      expect_no_notice { create(:report, reportable: a_catch, user: create(:user)) }
      expect(trophy.catch).to eq(b_catch)
    end

    it 'when the holder\'s catch is cleared of review and takes the record back' do
      report = create(:report, reportable: a_catch, user: create(:user))
      expect(trophy.catch).to eq(b_catch)

      expect_no_notice { report.update!(status: :dismissed) }
      expect(trophy.catch).to eq(a_catch)
    end

    it 'when an admin revokes the holder\'s trophy' do
      expect_no_notice { trophy.revoke! }
      expect(trophy.catch).to eq(b_catch)
    end

    it 'when the holder\'s catch is deleted' do
      expect_no_notice { a_catch.destroy! }
      expect(trophy.catch).to eq(b_catch)
    end

    it 'when the holder\'s catch is moved to another species' do
      other_fish = create(:fish)

      expect_no_notice { a_catch.update!(fish: other_fish) }
      expect(trophy.catch).to eq(b_catch)
      expect(trophy(species: other_fish).catch).to eq(a_catch)
    end

    it 'when the holder lowers their own catch below the challenger\'s' do
      expect_no_notice { a_catch.update!(length: 10) }
      expect(trophy.catch).to eq(b_catch)
    end

    it 'when the challenger\'s catch only ties the record' do
      # The challenger's catch is the older one, so on a tie it takes the row.
      b_catch.update_columns(created_at: 3.days.ago)

      expect_no_notice { b_catch.update!(length: 25) }
      expect(trophy.catch).to eq(b_catch)
    end

    it 'when the previous holder was no longer competing (parked for a review)' do
      b_catch.destroy!
      create(:report, reportable: a_catch, user: create(:user))
      expect(trophy.catch).to eq(a_catch)

      expect_no_notice { catch_for(challenger, length: 30) }
      expect(trophy.catch.user).to eq(challenger)
    end

    it 'when the previous holder\'s photo was removed before the record fell' do
      a_catch.photo.purge
      expect(trophy.catch).to eq(a_catch)

      expect_no_notice { catch_for(challenger, length: 30) }
      expect(trophy.catch.user).to eq(challenger)
    end

    it 'when the challenger beats a record they already held' do
      a_catch.update!(public: false)
      expect(trophy.catch).to eq(b_catch)

      expect_no_notice { catch_for(challenger, length: 30) }
      expect(trophy.catch.length).to eq(30)
    end

    it 'when the awarder re-runs with nothing changed' do
      expect_no_notice do
        TrophyAwarder.reevaluate_for(fish.id)
        TrophyAwarder.reevaluate_for(a_catch)
        TrophyAwarder.reevaluate_for(b_catch)
      end
      expect(trophy.catch).to eq(a_catch)
    end

    it 'when rake trophies:reevaluate_private re-awards a stale row' do
      Rails.application.load_tasks if Rake::Task.tasks.empty?
      task = Rake::Task['trophies:reevaluate_private']
      task.reenable
      a_catch.update_column(:public, false)
      original = ENV.fetch('APPLY', nil)
      ENV['APPLY'] = '1'

      expect_no_notice { expect { task.invoke }.to output.to_stdout }
      expect(trophy.catch).to eq(b_catch)
    ensure
      ENV['APPLY'] = original
    end
  end

  describe 'blocks and the flag' do
    let!(:a_catch) { catch_for(holder_angler, length: 20) }

    it 'queues nothing across a block, in either direction' do
      Block.create!(blocker: holder_angler, blocked: challenger)
      expect { catch_for(challenger, length: 25) }.not_to have_enqueued_job(TrophyBeatenNoticeJob)

      other = create(:user, id: User.maximum(:id).to_i + 300_000)
      Block.create!(blocker: other, blocked: challenger)
      expect { catch_for(other, length: 30) }.not_to have_enqueued_job(TrophyBeatenNoticeJob)
      expect(trophy.catch.user).to eq(other)
    end

    it 'queues nothing with the flag off for the previous holder' do
      flag_off_for(holder_angler)

      expect { catch_for(challenger, length: 25) }.not_to have_enqueued_job(TrophyBeatenNoticeJob)
      expect(trophy.catch.user).to eq(challenger)
    end
  end

  # The words the mailer and the push share. Built from unsaved records: Copy
  # reads only the trophy's species, category and value and the previous
  # catch's measurement.
  describe TrophyBeatenNotice::Copy do
    let(:pike) { build(:fish, name: 'Northern Pike') }

    def copy_for(category, previous:, holder:)
      measures = ->(value) { category == :length ? { length: value } : { weight: value } }
      holder_catch = build(:catch, fish: pike, **measures.call(holder))
      previous_catch = build(:catch, fish: pike, **measures.call(previous))
      described_class.new(build(:trophy, fish: pike, category: category, catch: holder_catch), previous_catch)
    end

    it 'names the species in lower case under its category title, with whole inches for a length record' do
      copy = copy_for(:length, previous: 24, holder: 26)

      expect([copy.species, copy.trophy_title, copy.previous_measure, copy.new_measure])
        .to eq(['northern pike', 'Longest Northern Pike', '24-inch', '26-inch'])
    end

    it 'rounds a weight record to one decimal, in pounds' do
      copy = copy_for(:weight, previous: 5.24, holder: 6.76)

      expect([copy.trophy_title, copy.previous_measure, copy.new_measure])
        .to eq(['Heaviest Northern Pike', '5.2-pound', '6.8-pound'])
    end
  end
end

# frozen_string_literal: true

require 'rails_helper'

# ModeratePhotoJob downloads the photo it screens, so it must never be enqueued
# before Active Storage has written the file to the storage service. Both run
# around the commit of the same save: Active Storage uploads from an
# `after_commit` that `has_one_attached` registers, and PhotoModeratable enqueues
# the job. If the job is enqueued first, an in-process worker thread can reach
# `attachment.download` before the file exists and the photo is never screened.
RSpec.describe PhotoModeratable, :photo_moderation do
  # One entry per `perform_async` call: the job arguments, and whether the blob's
  # file was already in the storage service at that moment.
  let(:enqueued) { [] }

  before do
    allow(ModeratePhotoJob).to receive(:perform_async) do |type, id, name|
      blob = ActiveStorage::Attachment.find_by(record_type: type, record_id: id, name: name)&.blob
      enqueued << { args: [type, id, name], stored: blob.present? && blob.service.exist?(blob.key) }
    end
  end

  def image(bytes = 'img-bytes')
    { io: StringIO.new(bytes), filename: 'x.png', content_type: 'image/png' }
  end

  shared_examples 'moderation enqueued only after the upload' do |attachment_name|
    let(:job_args) { [record.class.name, record.id, attachment_name.to_s] }

    it 'has stored the file when a record is created with a photo' do
      record.public_send(attachment_name).attach(image)
      record.save!

      expect(enqueued).to eq([{ args: job_args, stored: true }])
    end

    it 'has stored the file when a photo is attached to a persisted record' do
      record.save!
      enqueued.clear

      record.public_send(attachment_name).attach(image)

      expect(enqueued).to eq([{ args: job_args, stored: true }])
    end

    it 'has stored the new file when a photo is replaced on update' do
      record.public_send(attachment_name).attach(image('first'))
      record.save!
      enqueued.clear

      record.update!(attachment_name => image('second'))

      expect(enqueued).to eq([{ args: job_args, stored: true }])
      expect(record.reload.public_send(attachment_name).download).to eq('second')
    end

    it 'enqueues once when the record is saved twice in one transaction' do
      record.save!
      enqueued.clear

      record.class.transaction do
        record.update!(attachment_name => image)
        record.save!
        expect(enqueued).to be_empty
      end

      expect(enqueued).to eq([{ args: job_args, stored: true }])
    end

    it 'enqueues nothing when the upload is rolled back' do
      record.save!
      enqueued.clear

      record.class.transaction do
        record.update!(attachment_name => image)
        raise ActiveRecord::Rollback
      end

      expect(enqueued).to be_empty
    end

    it 'does not re-moderate an unchanged photo when another save follows' do
      record.public_send(attachment_name).attach(image)
      record.save!
      enqueued.clear

      record.save!

      expect(enqueued).to be_empty
    end

    it 'skips trusted house assets (skip_photo_moderation)' do
      record.skip_photo_moderation = true
      record.public_send(attachment_name).attach(image)
      record.save!

      expect(enqueued).to be_empty
      expect(record.public_send(attachment_name)).to be_attached
    end
  end

  describe 'User#avatar' do
    let(:record) { build(:user) }

    it_behaves_like 'moderation enqueued only after the upload', :avatar

    it 'does not moderate a preset avatar' do
      record.save!
      enqueued.clear

      expect(DefaultAvatars.attach(record, DefaultAvatars.keys.first)).to be(true)

      expect(enqueued).to be_empty
      expect(record.avatar).to be_attached
    end
  end

  describe 'Post#photo' do
    let(:record) { build(:post) }

    it_behaves_like 'moderation enqueued only after the upload', :photo
  end

  describe 'Catch#photo' do
    let(:record) { build(:catch) }

    it_behaves_like 'moderation enqueued only after the upload', :photo
  end

  # The ordering must not depend on where a model happens to write
  # `include PhotoModeratable` / `moderates_photo` relative to `has_one_attached`,
  # nor on which way round Rails runs after_commit callbacks
  # (`run_after_transaction_callbacks_in_order_defined`, read when a callback is
  # declared). Build a throwaway model for every combination.
  describe 'declaration order' do
    # `declarations` runs in the class body, in the order under test.
    def define_probe(in_order_defined:, &declarations)
      original = ActiveRecord.run_after_transaction_callbacks_in_order_defined
      ActiveRecord.run_after_transaction_callbacks_in_order_defined = in_order_defined
      probe = Class.new(ApplicationRecord) do
        self.table_name = 'fishes'
        class_eval(&declarations)
      end
      stub_const('PhotoModerationProbe', probe)
    ensure
      ActiveRecord.run_after_transaction_callbacks_in_order_defined = original
    end

    orders = {
      'before' => lambda { |*|
        include PhotoModeratable

        moderates_photo :photo
        has_one_attached :photo
      },
      'after' => lambda { |*|
        has_one_attached :photo
        include PhotoModeratable

        moderates_photo :photo
      }
    }

    orders.to_a.product([true, false]).each do |(position, declarations), in_order_defined|
      context "with moderation declared #{position} the attachment and " \
              "after_commit callbacks run in #{in_order_defined ? 'defined' : 'reverse'} order" do
        let(:probe) { define_probe(in_order_defined: in_order_defined, &declarations) }

        it 'has stored the file on create and on a later attach' do
          record = probe.new(name: "Probe #{SecureRandom.hex(4)}")
          record.photo.attach(image)
          record.save!
          record.photo.attach(image('again'))

          expect(enqueued).to eq([{ args: ['PhotoModerationProbe', record.id, 'photo'], stored: true }] * 2)
        end
      end
    end
  end
end

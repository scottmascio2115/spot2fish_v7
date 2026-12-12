# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PhotoScreening do
  let(:blob) { ActiveStorage::Blob.create_and_upload!(io: StringIO.new('img'), filename: 'x.png') }

  def screening
    described_class.find_by(blob_id: blob.id)
  end

  it 'records a verdict once per stored file' do
    described_class.record_verdict(blob.id, safe: true)
    described_class.record_verdict(blob.id, safe: false)

    expect(described_class.where(blob_id: blob.id).count).to eq(1)
    expect(screening.status).to eq('flagged')
  end

  it 'counts each job that gave up' do
    3.times { described_class.record_failure(blob.id) }

    expect(screening).to have_attributes(status: 'failed', attempts: 3)
  end

  it 'never lets a failure overwrite a verdict' do
    described_class.record_verdict(blob.id, safe: true)
    described_class.record_failure(blob.id)

    expect(screening).to have_attributes(status: 'safe', attempts: 0)
  end

  it 'lets a verdict replace a failure' do
    described_class.record_failure(blob.id)
    described_class.record_verdict(blob.id, safe: true)

    expect(screening.status).to eq('safe')
  end

  it 'ignores a failure with no file, or a file that is already gone' do
    expect { described_class.record_failure(nil) }.not_to change(described_class, :count)
    expect { described_class.record_failure(-1) }.not_to raise_error
    expect { described_class.record_verdict(-1, safe: true) }.not_to raise_error
  end

  it 'goes with its file' do
    described_class.record_verdict(blob.id, safe: true)

    expect { blob.purge }.to change(described_class, :count).by(-1)
  end

  it 'accepts only the three statuses' do
    expect(described_class.new(blob: blob, status: 'maybe')).not_to be_valid
  end
end

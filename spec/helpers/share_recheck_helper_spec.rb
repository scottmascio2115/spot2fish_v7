# frozen_string_literal: true

require 'rails_helper'

# S2F-172: the request and the flag are checked before the angler is looked up.
RSpec.describe ShareRecheckHelper do
  let(:angler) { build_stubbed(:user) }
  let(:frame_request) { false }
  let(:recheck) { instance_double(ShareRecheck, due?: true) }

  before do
    without_partial_double_verification do
      allow(helper).to receive_messages(current_user: angler, turbo_frame_request?: frame_request)
    end
    allow(ShareRecheck).to receive(:new).with(angler).and_return(recheck)
  end

  it 'answers what ShareRecheck says on a fresh page load' do
    expect(helper.share_recheck_due?).to be(true)

    allow(recheck).to receive(:due?).and_return(false)
    expect(helper.share_recheck_due?).to be(false)
  end

  it 'is false on a paged request, without a lookup' do
    controller.params[:page] = '2'

    expect(helper.share_recheck_due?).to be(false)
    expect(ShareRecheck).not_to have_received(:new)
  end

  context 'with a Turbo frame request' do
    let(:frame_request) { true }

    it 'is false, without a lookup' do
      expect(helper.share_recheck_due?).to be(false)
      expect(ShareRecheck).not_to have_received(:new)
    end
  end

  it 'is false with the flag off for the angler, without a lookup' do
    allow(FeatureFlag).to receive(:enabled?).with(:share_recheck_note, angler).and_return(false)

    expect(helper.share_recheck_due?).to be(false)
    expect(ShareRecheck).not_to have_received(:new)
  end
end

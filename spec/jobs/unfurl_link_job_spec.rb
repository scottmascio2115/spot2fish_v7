# frozen_string_literal: true

require 'rails_helper'
require 'turbo/broadcastable/test_helper'

RSpec.describe UnfurlLinkJob, type: :job do
  include Turbo::Broadcastable::TestHelper

  let(:post) { create(:post, body: nil, link_url: 'https://example.com/article', link_provider: 'web') }
  let(:metadata) do
    { link_title: 'Best Bass Spots', link_description: 'A guide', link_image_url: 'https://example.com/og.jpg' }
  end

  describe '#perform' do
    context 'when metadata is found' do
      before do
        allow_any_instance_of(described_class).to receive(:unfurlable?).and_return(true)
        allow_any_instance_of(described_class).to receive(:fetch_metadata).and_return(metadata)
      end

      it 'stores the unfurled metadata on the post' do
        described_class.new.perform(post.id)
        expect(post.reload.link_title).to eq('Best Bass Spots')
      end

      it 'broadcasts the populated link card to the post stream' do
        expect(Turbo::StreamsChannel).to receive(:broadcast_update_to)
          .with(post, hash_including(target: ActionView::RecordIdentifier.dom_id(post, :link)))
        described_class.new.perform(post.id)
      end

      # Guards the background-job render context: the broadcast renders posts/_link
      # with no request and no current_user, so a regression that reaches for either
      # would be swallowed by the job's rescue and only surface in production.
      it 'broadcasts a fully rendered link card targeting the post link region' do
        described_class.new.perform(post.id)

        streams = capture_turbo_stream_broadcasts(post)
        expect(streams.size).to eq(1)
        action = streams.first
        expect(action['target']).to eq(ActionView::RecordIdentifier.dom_id(post, :link))
        expect(action.to_html).to include('m3-post-card__link-card').and include('Best Bass Spots')
      end
    end

    context 'when no metadata is found' do
      before do
        allow_any_instance_of(described_class).to receive(:unfurlable?).and_return(true)
        allow_any_instance_of(described_class).to receive(:fetch_metadata).and_return({})
      end

      it 'does not broadcast' do
        expect(Turbo::StreamsChannel).not_to receive(:broadcast_update_to)
        described_class.new.perform(post.id)
      end
    end
  end
end

# frozen_string_literal: true

require 'rails_helper'

# Two helper branches no page test reaches: an iPhone HEIC upload (browsers
# cannot show HEIC, so it must be served as a JPEG variant), and the analytics
# ids, which only render in production.
RSpec.describe 'HEIC photos and analytics ids in helpers', type: :helper do
  describe ApplicationHelper do
    let(:post) { create(:post) }

    def attach(content_type, filename)
      post.skip_photo_moderation = true if post.respond_to?(:skip_photo_moderation=)
      post.photo.attach(io: StringIO.new('img'), filename: filename, content_type: content_type,
                        identify: false)
      post.photo
    end

    %w[image/heic image/heif].each do |type|
      it "serves a #{type} upload as a JPEG variant" do
        image = helper.web_image(attach(type, 'IMG_0001.HEIC'))

        expect(image).to be_a(ActiveStorage::VariantWithRecord).or be_a(ActiveStorage::Variant)
        expect(image.variation.transformations).to eq(format: :jpg)
      end
    end

    it 'caps the size of a HEIC variant when asked to' do
      image = helper.web_image(attach('image/heic', 'IMG_0001.HEIC'), resize_to_limit: [800, 800])

      expect(image.variation.transformations).to eq(format: :jpg, resize_to_limit: [800, 800])
    end

    it 'serves a JPEG as it is, without reprocessing' do
      photo = attach('image/jpeg', 'fish.jpg')

      expect(helper.web_image(photo, resize_to_limit: [800, 800])).to equal(photo)
    end

    it 'passes through something that is not an attachment (an asset path)' do
      expect(helper.web_image('avatars/default.png')).to eq('avatars/default.png')
    end

    it 'reads the Turnstile site key from the verifier' do
      allow(TurnstileVerifier).to receive(:site_key).and_return('site-key-123')

      expect(helper.turnstile_site_key).to eq('site-key-123')
    end
  end

  describe SeoHelper do
    before do
      allow(ENV).to receive(:[]).and_call_original
      allow(Rails.application.credentials).to receive_messages(GA_MEASUREMENT_ID: nil, PLAUSIBLE_DOMAIN: nil)
    end

    it 'falls back to the environment for the analytics ids' do
      allow(ENV).to receive(:[]).with('GA_MEASUREMENT_ID').and_return('G-FROMENV')
      allow(ENV).to receive(:[]).with('PLAUSIBLE_DOMAIN').and_return('example.test')

      expect(helper.ga_measurement_id).to eq('G-FROMENV')
      expect(helper.plausible_domain).to eq('example.test')
    end

    it 'prefers the credentials over the environment' do
      allow(Rails.application.credentials).to receive_messages(GA_MEASUREMENT_ID: 'G-CRED', PLAUSIBLE_DOMAIN: 'c.test')
      allow(ENV).to receive(:[]).with('GA_MEASUREMENT_ID').and_return('G-FROMENV')

      expect(helper.ga_measurement_id).to eq('G-CRED')
      expect(helper.plausible_domain).to eq('c.test')
    end

    it 'is nil when neither is set, so no analytics tag is rendered' do
      allow(ENV).to receive(:[]).with('GA_MEASUREMENT_ID').and_return('')
      allow(ENV).to receive(:[]).with('PLAUSIBLE_DOMAIN').and_return(nil)

      expect(helper.ga_measurement_id).to be_nil
      expect(helper.plausible_domain).to be_nil
    end
  end
end

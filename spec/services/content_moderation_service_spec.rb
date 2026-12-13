# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ContentModerationService do
  def analysis_response(categories)
    instance_double(
      HTTParty::Response,
      success?: true,
      code: 200,
      body: { categoriesAnalysis: categories }.to_json
    )
  end

  let(:png) { TestImages.png }

  describe '.configured?' do
    it 'is false when the endpoint or key is missing' do
      allow(described_class).to receive_messages(endpoint: nil, api_key: 'k')
      expect(described_class).not_to be_configured

      allow(described_class).to receive_messages(endpoint: 'https://x', api_key: nil)
      expect(described_class).not_to be_configured
    end

    it 'is true when both are present' do
      allow(described_class).to receive_messages(endpoint: 'https://x', api_key: 'k')
      expect(described_class).to be_configured
    end
  end

  # The image Azure was sent, decoded from the posted JSON body.
  def posted_image
    body = nil
    allow(described_class).to receive(:post) do |_url, options|
      body = options[:body]
      analysis_response([])
    end
    yield
    Base64.strict_decode64(JSON.parse(body).dig('image', 'content'))
  end

  def heic_capable_imagemagick?
    %w[magick convert].any? do |tool|
      `#{tool} -list format 2>/dev/null`.match?(/^\s*HEIC\S*\s+\S*\s*r/)
    rescue SystemCallError
      false
    end
  end

  # A refusal from Azure, with its documented error body shape.
  def azure_refusal(status, body = { error: { code: 'InvalidRequestBody', message: 'Not valid.' } }.to_json)
    instance_double(HTTParty::Response, success?: false, code: status, body:)
  end

  describe '#analyze_image' do
    before { allow(described_class).to receive(:threshold).and_return(4) }

    it 'sends a large photo as a JPEG of at most 2048 px and under 4 MB' do
      original = TestImages.png(width: 6000, height: 4000, noise: true)
      expect(original.bytesize).to be > 4.megabytes

      sent = posted_image { described_class.new.analyze_image(original) }

      expect(TestImages.jpeg?(sent)).to be(true)
      expect(sent.bytesize).to be < 4.megabytes
      expect(TestImages.dimensions(sent)).to eq([2048, 1365])
    end

    it 'sends a HEIC photo as a JPEG' do
      unless heic_capable_imagemagick?
        raise 'ImageMagick with HEIC support is required here (AZURITE_REQUIRED is set)' if AzuriteHelper.required?

        # test-off: a developer machine may have an ImageMagick without HEIC |
        # tracking: storage-azurite.yml installs one and sets AZURITE_REQUIRED, which turns this skip into a failure
        skip 'needs ImageMagick with HEIC support' # rubocop:disable RSpec/Pending
      end

      sent = posted_image { described_class.new.analyze_image(file_fixture('sample.heic').binread) }

      expect(TestImages.jpeg?(sent)).to be(true)
      expect(TestImages.dimensions(sent)).to eq([64, 48])
    end

    it 'never enlarges a small photo' do
      sent = posted_image { described_class.new.analyze_image(TestImages.png(width: 64, height: 48)) }

      expect(TestImages.jpeg?(sent)).to be(true)
      expect(TestImages.dimensions(sent)).to eq([64, 48])
    end

    it 'sends only the first frame of an animated GIF' do
      sent = posted_image { described_class.new.analyze_image(TestImages.gif(frames: 3)) }

      expect(TestImages.jpeg?(sent)).to be(true)
      expect(MiniMagick::Image.read(sent).layers.size).to eq(1)
    end

    it 'strips the location from a photo before it leaves the app' do
      original = file_fixture('gps.jpg').binread
      expect(PhotoMetadata.exif(original)[:gps_entries]).to be_positive

      sent = posted_image { described_class.new.analyze_image(original) }

      expect(PhotoMetadata.exif(sent)).to be_nil
    end

    it 'raises PermanentError without calling Azure for a file ImageMagick cannot read' do
      allow(described_class).to receive(:post)

      expect { described_class.new.analyze_image('not an image') }
        .to raise_error(ContentModerationService::PermanentError)
      expect(described_class).not_to have_received(:post)
    end

    it 'raises PermanentError for 400, 401, 403, 404, 413 and 415' do
      [400, 401, 403, 404, 413, 415].each do |status|
        allow(described_class).to receive(:post).and_return(azure_refusal(status))

        expect { described_class.new.analyze_image(png) }
          .to raise_error(ContentModerationService::PermanentError) { |error| expect(error.status).to eq(status) }
      end
    end

    it 'raises the transient Error, not PermanentError, for 429 and 500' do
      [429, 500, 503].each do |status|
        allow(described_class).to receive(:post).and_return(azure_refusal(status))

        expect { described_class.new.analyze_image(png) }.to raise_error(ContentModerationService::Error) { |error|
          expect(error).not_to be_a(ContentModerationService::PermanentError)
          expect(error.status).to eq(status)
        }
      end
    end

    it "includes Azure's status, code and message in the error, truncated" do
      message = "Image size is too large.\u0000\n\tCheck the size. #{'x' * 300}"
      allow(described_class).to receive(:post)
        .and_return(azure_refusal(400, { error: { code: 'InvalidRequestBody', message: } }.to_json))

      expect { described_class.new.analyze_image(png) }.to raise_error(ContentModerationService::PermanentError) { |e|
        expect(e.azure_code).to eq('InvalidRequestBody')
        expect(e.azure_message).to start_with('Image size is too large.Check the size. xxx')
        expect(e.azure_message.length).to eq(200)
        expect(e.azure_message).not_to match(/[[:cntrl:]]/)
        expect(e.message).to eq('Content Safety request failed: status=400 code=InvalidRequestBody ' \
                                "message=#{e.azure_message}")
        expect(e.message).not_to include(Base64.strict_encode64(png)[0, 40])
      }
    end

    it "falls back to 'unknown' when Azure's error body is not JSON, not an object or has no error details" do
      ['<html>Bad Request</html>', '[{"error":{"code":"x"}}]', '"Bad Request"', '{"other":1}', '{"error":"flat"}', '',
       nil].each do |body|
        allow(described_class).to receive(:post).and_return(azure_refusal(400, body))

        expect { described_class.new.analyze_image(png) }.to raise_error(ContentModerationService::PermanentError) { |e|
          expect([e.status, e.azure_code, e.azure_message]).to eq([400, 'unknown', 'unknown'])
        }
      end
    end

    it 'is safe when every category is below the threshold' do
      allow(described_class).to receive(:post).and_return(
        analysis_response([{ 'category' => 'Sexual', 'severity' => 2 },
                           { 'category' => 'Violence', 'severity' => 0 }])
      )

      result = described_class.new.analyze_image(png)

      expect(result).to be_safe
      expect(result.flagged).to be_empty
    end

    it 'flags categories at or above the threshold' do
      allow(described_class).to receive(:post).and_return(
        analysis_response([{ 'category' => 'Sexual', 'severity' => 6 },
                           { 'category' => 'Violence', 'severity' => 4 },
                           { 'category' => 'Hate', 'severity' => 2 }])
      )

      result = described_class.new.analyze_image(png)

      expect(result).not_to be_safe
      expect(result.summary).to eq('Sexual (6), Violence (4)')
    end

    it 'raises on a non-success response' do
      allow(described_class).to receive(:post)
        .and_return(instance_double(HTTParty::Response, success?: false, code: 429, body: ''))

      expect { described_class.new.analyze_image(png) }
        .to raise_error(ContentModerationService::Error)
    end

    it 'raises on an unparseable body' do
      allow(described_class).to receive(:post)
        .and_return(instance_double(HTTParty::Response, success?: true, code: 200, body: 'not json'))

      expect { described_class.new.analyze_image(png) }
        .to raise_error(ContentModerationService::Error)
    end
  end
end

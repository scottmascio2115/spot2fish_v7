# frozen_string_literal: true

require 'rails_helper'

# spec/fixtures/files/gps.{jpg,heic,png} were written by a real image encoder
# (Apple ImageIO) with a GPS position, orientation 6 and a camera make, the
# way a phone writes them.
RSpec.describe PhotoLocationScrubber do
  def fixture(name)
    Rails.root.join('spec/fixtures/files', name).binread
  end

  # The fixture latitude as EXIF stores it: three rationals.
  def latitude_degrees_and_minutes(order)
    [27, 1, 7, 1].pack(order * 4)
  end

  %w[gps.jpg gps.heic].each do |name|
    describe "a #{File.extname(name).delete('.').upcase} photo taken with location on" do
      let(:original) { fixture(name) }
      let(:scrubbed) { described_class.scrub(original) }

      it 'starts out carrying a GPS position' do
        expect(PhotoMetadata.exif(original)[:gps_entries]).to be > 0
        expect(original).to include(latitude_degrees_and_minutes('N'))
      end

      it 'has its GPS directory emptied and the coordinates overwritten' do
        expect(PhotoMetadata.exif(scrubbed)[:gps_entries]).to eq(0)
        expect(scrubbed).not_to include(latitude_degrees_and_minutes('N'))
        expect(scrubbed).not_to include(latitude_degrees_and_minutes('V'))
      end

      it 'keeps its length, its orientation and every byte outside the GPS data' do
        expect(scrubbed.bytesize).to eq(original.bytesize)
        expect(PhotoMetadata.exif(scrubbed)[:orientation]).to eq(6)
        expect(scrubbed).to include('TestCam')
        changed = original.bytes.zip(scrubbed.bytes).count { |before, after| before != after }
        expect(changed).to be_between(1, 200)
      end

      it 'has nothing left to remove the second time' do
        expect(described_class.scrub(scrubbed)).to equal(scrubbed)
      end
    end
  end

  describe 'a PNG whose position is in XMP text' do
    let(:original) { fixture('gps.png') }
    let(:scrubbed) { described_class.scrub(original) }

    it 'blanks the coordinates and keeps every chunk checksum valid' do
      expect(original).to match(%r{<exif:GPSLatitude>[0-9,.]+N</exif:GPSLatitude>}n)

      expect(scrubbed).to match(%r{<exif:GPSLatitude> +</exif:GPSLatitude>}n)
      expect(scrubbed).to match(%r{<exif:GPSLongitude> +</exif:GPSLongitude>}n)
      expect(scrubbed.bytesize).to eq(original.bytesize)
      expect(PhotoMetadata.png_checksums_valid?(scrubbed)).to be(true)
    end
  end

  it 'blanks XMP coordinates written as attributes, in either quote style' do
    xmp = %(<rdf:Description exif:GPSLatitude="27,7.4N" exif:GPSLongitude='83,39.2W' exif:Flash="0"/>).b

    scrubbed = described_class.scrub("JUNK#{xmp}JUNK".b)

    expect(scrubbed).to include(%(exif:GPSLatitude="       ")).and include(%(exif:GPSLongitude='        '))
    expect(scrubbed).to include('exif:Flash="0"')
  end

  %i[little big].each do |order|
    it "empties a #{order}-endian EXIF block wherever it sits in a container (WebP, HEIF)" do
      tiff = PhotoMetadata.tiff_with_gps(order: order)
      bare = "RIFF\x00\x00\x00\x00WEBPEXIF".b + tiff + 'trailing image data'.b
      prefixed = 'ftypheic....'.b + "Exif\x00\x00".b + tiff + 'mdat'.b

      [bare, prefixed].each do |container|
        scrubbed = described_class.scrub(container)

        expect(scrubbed.bytesize).to eq(container.bytesize)
        expect(scrubbed).not_to include(tiff[-24, 24])
        expect(scrubbed).to end_with(container[-4, 4])
      end
    end
  end

  it 'returns the very same data for a picture with no position in it' do
    plain = fixture('sample.png')

    expect(described_class.scrub(plain)).to equal(plain)
    expect(MiniMagick::Image.read(described_class.scrub(plain)).dimensions).to eq([16, 16])
    expect(described_class.scrub(fixture('sample.heic')).bytesize).to eq(fixture('sample.heic').bytesize)
  end

  it 'leaves bytes that only look like an EXIF header alone, without raising' do
    lookalikes = [
      "Exif\x00\x00II*\x00".b,                                # cut off after the header
      "Exif\x00\x00II*\x00\xFF\xFF\xFF\xFF".b + ('x' * 50),   # first directory far outside the data
      "MM\x00*\x00\x00\x00\x08\xFF\xFF".b + ('y' * 50),       # an impossible entry count
      "II*\x00\x08\x00\x00\x00\x01\x00\x25\x88\x04\x00\x01\x00\x00\x00\xF0\xFF\xFF\x7F\x00\x00\x00\x00".b
    ]

    lookalikes.each { |data| expect(described_class.scrub(data)).to eq(data) }
  end

  it 'does not raise on arbitrary bytes' do
    random = Random.new(42)

    20.times do
      data = random.bytes(4096) + "Exif\x00\x00MM\x00*".b + random.bytes(512)
      expect { described_class.scrub(data) }.not_to raise_error
    end
  end

  describe '.scrub_file!' do
    it 'rewrites a file in place and says whether it changed anything' do
      Tempfile.create(['catch', '.jpg'], binmode: true) do |file|
        file.write(fixture('gps.jpg'))
        file.flush

        expect(described_class.scrub_file!(file.path)).to eq(:scrubbed)
        expect(PhotoMetadata.exif(File.binread(file.path))[:gps_entries]).to eq(0)
        expect(File.size(file.path)).to eq(fixture('gps.jpg').bytesize)
        expect(described_class.scrub_file!(file.path)).to eq(:unchanged)
      end
    end

    it 'does not read a file larger than any accepted upload' do
      Tempfile.create('huge') do |file|
        allow(File).to receive(:size).with(file.path).and_return(described_class::MAX_BYTES + 1)
        allow(File).to receive(:binread).and_call_original

        expect(described_class.scrub_file!(file.path)).to eq(:unchanged)
        expect(File).not_to have_received(:binread)
      end
    end
  end
end

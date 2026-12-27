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

  describe 'every byte of the GPS data, built by hand' do
    let(:zeros) { ->(size) { "\x00".b * size } }

    def entry(tag, type, count, value = nil, pointer: nil)
      PhotoMetadata::GpsEntry.new(tag: tag, type: type, number: count, value: value.to_s.b, pointer: pointer)
    end

    def rational(tag, numbers, order)
      entry(tag, PhotoMetadata::RATIONAL, 3, numbers.pack(order == :little ? 'V*' : 'N*'))
    end

    # Offsets where `after` differs from `before` (same length).
    def changed_offsets(before, after)
      (0...before.bytesize).reject { |index| before.getbyte(index) == after.getbyte(index) }
    end

    def bytes_at(data, range) = data.byteslice(range.begin, range.size)

    %i[little big].each do |order|
      it "zeroes every byte of each RATIONAL coordinate (#{order}-endian)" do
        block = PhotoMetadata.gps_block(
          [entry(1, PhotoMetadata::ASCII, 2, 'N'), rational(2, [27, 1, 7, 1, 2444, 100], order),
           entry(3, PhotoMetadata::ASCII, 2, 'W'), rational(4, [82, 1, 39, 1, 1234, 100], order)],
          order: order, tail: 'image data that follows the block'
        )
        latitude = block.value_ranges[1]
        longitude = block.value_ranges[3]

        scrubbed = described_class.scrub(block.data)

        expect(scrubbed.bytesize).to eq(block.data.bytesize)
        [latitude, longitude].each do |range|
          expect(range.size).to eq(24)
          expect(bytes_at(block.data, range)).not_to eq(zeros.call(24))
          expect(scrubbed.byteslice(range.begin, 24)).to eq(zeros.call(24))
        end
        expect(PhotoMetadata.exif("Exif\x00\x00".b + scrubbed)[:gps_entries]).to eq(0)
        expect(bytes_at(scrubbed, block.gps_directory)).to eq(zeros.call(2 + (4 * 12)))
        wiped = [block.gps_directory, latitude, longitude]
        expect(changed_offsets(block.data, scrubbed).reject { |index| wiped.any? { |range| range.cover?(index) } })
          .to be_empty
      end
    end

    it 'treats a 4-byte value as inline' do
      # A GPSVersionID (four BYTEs) whose bytes, read as an offset, point at the image data after the block.
      block = PhotoMetadata.gps_block([entry(0, PhotoMetadata::BYTE, 4, pointer: :tail)],
                                      tail: 'image data a pointer would hit')

      scrubbed = described_class.scrub(block.data)

      expect(bytes_at(scrubbed, block.gps_directory)).to eq(zeros.call(2 + 12))
      expect(scrubbed.byteslice(block.tail..)).to eq('image data a pointer would hit')
      expect(changed_offsets(block.data, scrubbed)).to all(be_in(block.gps_directory))
    end

    it 'zeroes a 5-byte value' do
      block = PhotoMetadata.gps_block([entry(29, PhotoMetadata::ASCII, 5, "2026\x00")], tail: 'KEEP')

      scrubbed = described_class.scrub(block.data)

      expect(bytes_at(scrubbed, block.value_ranges[0])).to eq(zeros.call(5))
      expect(bytes_at(scrubbed, block.gps_directory)).to eq(zeros.call(2 + 12))
      expect(scrubbed).to end_with('KEEP')
      expect(changed_offsets(block.data, scrubbed))
        .to all(satisfy { |index| block.gps_directory.cover?(index) || block.value_ranges[0].cover?(index) })
    end

    it 'zeroes a value of exactly MAX_VALUE_BYTES and leaves a larger one' do
      largest = described_class::MAX_VALUE_BYTES
      expect(largest).to eq(65_536)

      at_limit = PhotoMetadata.gps_block([entry(27, PhotoMetadata::UNDEFINED, largest, 'G' * largest)], tail: 'KEEP')
      scrubbed = described_class.scrub(at_limit.data)
      expect(bytes_at(scrubbed, at_limit.value_ranges[0])).to eq(zeros.call(largest))
      expect(bytes_at(scrubbed, at_limit.gps_directory)).to eq(zeros.call(2 + 12))
      expect(scrubbed).to end_with('KEEP')

      over = PhotoMetadata.gps_block([entry(27, PhotoMetadata::UNDEFINED, largest + 1, 'G' * (largest + 1))],
                                     tail: 'KEEP')
      scrubbed = described_class.scrub(over.data)
      expect(bytes_at(scrubbed, over.value_ranges[0])).to eq('G' * (largest + 1))
      expect(bytes_at(scrubbed, over.gps_directory)).to eq(zeros.call(2 + 12))
      expect(changed_offsets(over.data, scrubbed)).to all(be_in(over.gps_directory))
    end

    it 'does not write past the end for a value pointer beyond the data' do
      # A latitude (24 bytes) said to start 10 bytes before the end of the data.
      block = PhotoMetadata.gps_block([entry(2, PhotoMetadata::RATIONAL, 3, pointer: :tail)], tail: 'x' * 10)

      scrubbed = nil
      expect { scrubbed = described_class.scrub(block.data) }.not_to raise_error

      expect(scrubbed.bytesize).to eq(block.data.bytesize)
      expect(bytes_at(scrubbed, block.gps_directory)).to eq(zeros.call(2 + 12))
      expect(scrubbed).to end_with('x' * 10)
    end

    it 'zeroes a value ending at the last byte' do
      block = PhotoMetadata.gps_block([rational(2, [27, 1, 7, 1, 2444, 100], :little)])
      expect(block.value_ranges[0].end).to eq(block.data.bytesize)

      scrubbed = described_class.scrub(block.data)

      expect(scrubbed.bytesize).to eq(block.data.bytesize)
      expect(scrubbed.byteslice(-24, 24)).to eq(zeros.call(24))
    end

    %i[little big].each do |order|
      it "empties a directory whose table ends at the last byte (#{order}-endian)" do
        block = PhotoMetadata.gps_block(
          [entry(1, PhotoMetadata::ASCII, 2, 'N'), rational(2, [27, 1, 7, 1, 2444, 100], order)],
          order: order, values_first: true, next_ifd: nil
        )
        expect(block.gps_directory.end).to eq(block.data.bytesize)

        scrubbed = described_class.scrub(block.data)

        expect(bytes_at(scrubbed, block.gps_directory)).to eq(zeros.call(2 + 24))
        expect(bytes_at(scrubbed, block.value_ranges[1])).to eq(zeros.call(24))
      end
    end

    it 'leaves a directory whose table runs past the end alone' do
      entries = Array.new(3) { entry(0, PhotoMetadata::BYTE, 4, "\x02\x02\x00\x00") }
      whole = PhotoMetadata.gps_block(entries, next_ifd: nil)
      cut = whole.data.byteslice(0, whole.data.bytesize - 1)

      expect(described_class.scrub(cut)).to equal(cut)
      expect(described_class.scrub(whole.data)).not_to eq(whole.data)
    end

    it 'accepts 512 entries and ignores 513' do
      expect(described_class::MAX_IFD_ENTRIES).to eq(512)
      refs = ->(count) { Array.new(count) { entry(1, PhotoMetadata::ASCII, 2, 'N') } }

      accepted = PhotoMetadata.gps_block(refs.call(512))
      scrubbed = described_class.scrub(accepted.data)
      expect(bytes_at(scrubbed, accepted.gps_directory)).to eq(zeros.call(2 + (512 * 12)))
      expect(PhotoMetadata.exif("Exif\x00\x00".b + scrubbed)[:gps_entries]).to eq(0)

      ignored = PhotoMetadata.gps_block(refs.call(513))
      expect(described_class.scrub(ignored.data)).to equal(ignored.data)
    end

    it 'finds a prefixed EXIF block whose first directory is not straight after the header' do
      block = PhotoMetadata.gps_block([rational(2, [27, 1, 7, 1, 2444, 100], :big)], order: :big, gap: "\x00\x00")
      photo = 'ftypheic....'.b + "Exif\x00\x00".b + block.data

      scrubbed = described_class.scrub(photo)

      expect(PhotoMetadata.exif(photo)[:gps_entries]).to eq(1)
      expect(PhotoMetadata.exif(scrubbed)[:gps_entries]).to eq(0)
      expect(scrubbed.byteslice(-24, 24)).to eq(zeros.call(24))
    end

    %i[little big].each do |order|
      it "zeroes every byte of an out-of-line GPS value of each TIFF type (#{order}-endian)" do
        PhotoMetadata::TIFF_TYPE_BYTES.each do |type, size|
          count = (5.0 / size).ceil # the fewest values longer than the 4-byte field
          value = (1..(count * size)).map { |index| 0x40 + index }.pack('C*')
          block = PhotoMetadata.gps_block([entry(2, type, count, value)], order: order, tail: 'T' * 16)
          range = block.value_ranges[0]

          scrubbed = described_class.scrub(block.data)

          expect(range.size).to be > 4
          expect(bytes_at(scrubbed, range)).to eq(zeros.call(range.size)), "type #{type}"
          expect(bytes_at(scrubbed, block.gps_directory)).to eq(zeros.call(2 + 12)), "type #{type}"
          expect(scrubbed.byteslice(range.end..)).to eq(block.data.byteslice(range.end..)), "type #{type}"
          expect(changed_offsets(block.data, scrubbed))
            .to all(satisfy { |index| block.gps_directory.cover?(index) || range.cover?(index) }), "type #{type}"
        end
      end
    end

    it 'zeroes an entry of an unknown type but leaves the bytes it points at' do
      [0, 13].product(%i[little big]).each do |type, order|
        block = PhotoMetadata.gps_block([entry(2, type, 5, pointer: :tail)], order: order,
                                                                             tail: 'image data a pointer would hit')

        scrubbed = described_class.scrub(block.data)

        expect(bytes_at(scrubbed, block.gps_directory)).to eq(zeros.call(2 + 12)), "type #{type}, #{order}"
        expect(scrubbed.byteslice(block.tail..)).to eq('image data a pointer would hit'), "type #{type}, #{order}"
        expect(changed_offsets(block.data, scrubbed)).to all(be_in(block.gps_directory)), "type #{type}, #{order}"
      end
    end

    it 'scrubs GPS found through a pointer entry that ends at the last byte' do
      # Header, then the GPS directory and its latitude, then the first
      # directory (IFD0) as the very last 14 bytes, with no next-directory
      # offset after it.
      latitude = [27, 1, 7, 1, 2444, 100].pack('V*')
      gps = [1].pack('v') + [2, PhotoMetadata::RATIONAL, 3].pack('vvV') + [26].pack('V') + [0].pack('V')
      ifd0 = [1].pack('v') + [PhotoMetadata::GPS_TAG, 4, 1].pack('vvV') + [8].pack('V')
      tiff = "II*\x00".b + [8 + gps.bytesize + latitude.bytesize].pack('V') + gps + latitude + ifd0
      photo = "Exif\x00\x00".b + tiff
      expect(photo.byteslice(-4, 4).unpack1('V')).to eq(8) # the pointer's value field is the last 4 bytes

      scrubbed = described_class.scrub(photo)

      expect(scrubbed.byteslice(6 + 8, gps.bytesize - 4)).to eq(zeros.call(2 + 12))
      expect(scrubbed.byteslice(6 + 8 + gps.bytesize, 24)).to eq(zeros.call(24))
      expect(scrubbed.byteslice(-ifd0.bytesize..)).to eq(ifd0)
    end

    it 'returns a block whose GPS directory is already empty as is' do
      block = PhotoMetadata.gps_block([], next_ifd: 0x0102_0304)

      expect(described_class.scrub(block.data)).to equal(block.data)
    end
  end

  it 'scrubs a non-binary String' do
    utf8 = PhotoMetadata.tiff_with_gps.dup.force_encoding(Encoding::UTF_8)

    scrubbed = described_class.scrub(utf8)

    expect(scrubbed.encoding).to eq(Encoding::BINARY)
    expect(scrubbed.bytesize).to eq(utf8.bytesize)
    expect(scrubbed.byteslice(-24, 24)).to eq("\x00".b * 24)
    expect(PhotoMetadata.exif("Exif\x00\x00".b + scrubbed)[:gps_entries]).to eq(0)
  end

  it 'leaves an empty XMP value alone' do
    xmp = %(<rdf:Description exif:GPSLatitude="" exif:Flash="0"/><exif:GPSLongitude></exif:GPSLongitude>).b

    expect(described_class.scrub(xmp)).to equal(xmp)
  end

  describe '.scrub_file!' do
    it 'scrubs a file of exactly MAX_BYTES' do
      Tempfile.create(['catch', '.jpg'], binmode: true) do |file|
        file.write(fixture('gps.jpg'))
        file.flush
        allow(File).to receive(:size).and_call_original
        allow(File).to receive(:size).with(file.path).and_return(described_class::MAX_BYTES)

        expect(described_class.scrub_file!(file.path)).to eq(:scrubbed)
        expect(PhotoMetadata.exif(File.binread(file.path))[:gps_entries]).to eq(0)
      end
    end

    it 'scrubs a file of exactly 25 MiB and leaves one byte more alone' do
      original_entries = PhotoMetadata.exif(fixture('gps.jpg'))[:gps_entries]
      expect(original_entries).to be_positive

      { 26_214_400 => :scrubbed, 26_214_401 => :unchanged }.each do |size, result|
        Tempfile.create(['catch', '.jpg'], binmode: true) do |file|
          file.write(fixture('gps.jpg'))
          file.flush
          allow(File).to receive(:size).and_call_original
          allow(File).to receive(:size).with(file.path).and_return(size)

          expect(described_class.scrub_file!(file.path)).to eq(result), "#{size} bytes"
          left = PhotoMetadata.exif(File.binread(file.path))[:gps_entries]
          expect(left).to eq(result == :scrubbed ? 0 : original_entries)
        end
      end
    end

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

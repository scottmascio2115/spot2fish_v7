# frozen_string_literal: true

# Reads the GPS directory out of a photo's EXIF, for specs that check it has
# been removed. Written independently of PhotoLocationScrubber (it walks the
# directories from the header rather than searching for them) so that the
# scrubber is not being checked against itself.
module PhotoMetadata
  ORIENTATION_TAG = 0x0112
  GPS_TAG = 0x8825

  # One EXIF block: the data, where its TIFF header starts, and its byte order.
  Block = Struct.new(:data, :base, :short, :long) do
    def uint16(offset) = data[offset, 2].unpack1(short)
    def uint32(offset) = data[offset, 4].unpack1(long)

    # tag => offset of the entry's 4-byte value field.
    def directory(offset)
      Array.new(uint16(offset)) do |index|
        entry = offset + 2 + (index * 12)
        [uint16(entry), entry + 8]
      end.to_h
    end

    def first_directory = directory(base + uint32(base + 4))

    # The directory an entry's value field points at.
    def directory_at(value_offset) = directory(base + uint32(value_offset))
  end

  module_function

  # { orientation:, gps_entries: } for the first EXIF block, or nil when the
  # file has none.
  def exif(data)
    block = first_block(data.b)
    return if block.nil?

    entries = block.first_directory
    { orientation: entries[ORIENTATION_TAG]&.then { |value| block.uint16(value) },
      gps_entries: entries.key?(GPS_TAG) ? block.directory_at(entries[GPS_TAG]).size : 0 }
  end

  # (HEIF also names the item type "Exif"; the block is the one followed by a
  # TIFF byte-order mark.)
  def first_block(data)
    start = [data.index("Exif\x00\x00II".b), data.index("Exif\x00\x00MM".b)].compact.min
    return if start.nil?

    little = data[start + 6, 2] == 'II'
    Block.new(data, start + 6, little ? 'v' : 'n', little ? 'V' : 'N')
  end

  # A minimal EXIF block (TIFF) holding a GPS directory with a latitude
  # reference and a latitude, for building containers the fixtures do not
  # cover. `order` is :little or :big.
  def tiff_with_gps(order: :little)
    short, long = order == :little ? %w[v V] : %w[n N]
    entry = "#{short}#{short}#{long}"
    [
      (order == :little ? "II*\x00" : "MM\x00*").b, [8].pack(long),                # header, first directory at 8
      [1].pack(short), [GPS_TAG, 4, 1, 26].pack(entry + long), [0].pack(long),     # first directory -> GPS at 26
      [2].pack(short), [1, 2, 2].pack(entry), "N\x00\x00\x00".b,                   # GPS: latitude ref
      [2, 5, 3, 56].pack(entry + long), [0].pack(long),                            # GPS: latitude at 56
      [27, 1, 7, 1, 2444, 100].pack(long * 6)                                      # 27 deg 7 min 24.44 sec
    ].join
  end

  def png_checksums_valid?(data)
    data = data.b
    offset = 8
    while offset + 12 <= data.bytesize
      length = data[offset, 4].unpack1('N')
      return false unless data[offset + 8 + length, 4].unpack1('N') == Zlib.crc32(data[offset + 4, 4 + length])

      offset += 12 + length
    end
    true
  end
end

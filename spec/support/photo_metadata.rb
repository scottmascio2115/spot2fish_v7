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

  # One entry of the GPS directory built by gps_block: `number` is the
  # entry's value count. A `value` longer than four bytes is stored outside
  # the directory and pointed to; a shorter one sits in the entry's value
  # field. `pointer` (an offset from the header, or :tail for the first byte
  # of the block's tail) is written into the value field instead, for
  # examples about where that field points.
  GpsEntry = Struct.new(:tag, :type, :number, :value, :pointer, keyword_init: true) do
    def out_of_line? = pointer.nil? && value.bytesize > 4
  end

  # A block built by gps_block and where its parts are, as offsets into
  # `data`: `gps_directory` covers the entry count and the entries,
  # `value_ranges` holds each entry's out-of-line value (nil for the others).
  GpsLayout = Struct.new(:data, :gps_directory, :value_ranges, :tail, keyword_init: true)

  BYTE = 1
  ASCII = 2
  RATIONAL = 5
  UNDEFINED = 7

  # Bytes per value of each TIFF 6.0 field type (section 2, "Types"), written
  # out here rather than read from the scrubber: BYTE, ASCII, SHORT, LONG,
  # RATIONAL, SBYTE, UNDEFINED, SSHORT, SLONG, SRATIONAL, FLOAT, DOUBLE.
  TIFF_TYPE_BYTES = { 1 => 1, 2 => 1, 3 => 2, 4 => 4, 5 => 8, 6 => 1,
                      7 => 1, 8 => 2, 9 => 4, 10 => 8, 11 => 4, 12 => 8 }.freeze

  # Lays out a TIFF block byte by byte: header, `gap`, a first directory
  # pointing at the GPS directory, then the GPS directory and its out-of-line
  # values (values first when `values_first`), then `tail`.
  class GpsBlockBuilder
    def initialize(entries, options)
      @entries = entries
      @options = options
      @short, @long = options[:order] == :little ? %w[v V] : %w[n N]
      @gap = options[:gap].b
    end

    def build(tail)
      GpsLayout.new(data: head + body + tail.b, gps_directory: gps_at...(gps_at + 2 + (12 * @entries.size)),
                    value_ranges: value_ranges, tail: tail_at)
    end

    private

    def values_first? = @options[:values_first]
    def next_ifd = @options[:next_ifd]
    def first_ifd = 8 + @gap.bytesize
    def directory_size = 2 + (12 * @entries.size) + (next_ifd.nil? ? 0 : 4)
    def values_at = values_first? ? first_ifd + 18 : first_ifd + 18 + directory_size
    def gps_at = values_first? ? values_at + values.bytesize : first_ifd + 18
    def tail_at = first_ifd + 18 + directory_size + values.bytesize
    def next_ifd_field = next_ifd.nil? ? '' : [next_ifd].pack(@long)
    def body = values_first? ? values + directory : directory + values
    def values = @entries.select(&:out_of_line?).map { |entry| entry.value.b }.join
    def entry_head(tag, type, length) = [tag, type, length].pack("#{@short}#{@short}#{@long}")

    def head
      (@options[:order] == :little ? "II*\x00" : "MM\x00*").b + [first_ifd].pack(@long) + @gap + [1].pack(@short) +
        entry_head(PhotoMetadata::GPS_TAG, 4, 1) + [gps_at, 0].pack(@long * 2)
    end

    def value_ranges
      cursor = values_at
      @entries.map do |entry|
        next unless entry.out_of_line?

        (cursor...(cursor += entry.value.bytesize))
      end
    end

    def directory
      fields = @entries.zip(value_ranges).map do |entry, range|
        entry_head(entry.tag, entry.type, entry.number) + field(entry, range)
      end
      [@options[:claimed]].pack(@short) + fields.join + next_ifd_field
    end

    def field(entry, range)
      return [entry.pointer == :tail ? tail_at : entry.pointer].pack(@long) if entry.pointer
      return [range.begin].pack(@long) if range

      entry.value.b.ljust(4, "\x00")
    end
  end

  # A GPS block for specs that name every byte range. `claimed` is the entry
  # count the GPS directory claims; `next_ifd: nil` leaves out the GPS
  # directory's trailing next-directory offset; `values_first` stores the
  # values before the GPS directory, so the directory is the last thing in
  # the block (with `next_ifd: nil`); `gap` is put between the header and the
  # first directory.
  def gps_block(entries, tail: '', **layout)
    options = { order: :little, claimed: entries.size, next_ifd: 0, values_first: false, gap: '' }.merge(layout)
    GpsBlockBuilder.new(entries, options).build(tail)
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

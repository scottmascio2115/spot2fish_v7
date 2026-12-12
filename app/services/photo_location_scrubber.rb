# frozen_string_literal: true

# Removes the place a photo was taken from the photo's own metadata.
#
# A phone or camera writes its GPS position into every picture (EXIF, and
# sometimes an XMP copy). Photos are served to other anglers as uploaded, so
# without this a public catch photo would carry the exact coordinates of the
# spot whose location the app otherwise rounds for everyone but its owner.
#
# It edits bytes in place and never changes the file's length or structure,
# so it cannot turn a picture into one a browser will not show:
#
#   * every EXIF block in the file is found by its TIFF header (JPEG APP1,
#     HEIC/HEIF Exif items, PNG eXIf, WebP EXIF chunks, and the secondary
#     images some phones embed all use the same block);
#   * the block's GPS directory is emptied: its entry count becomes zero and
#     its entries and their values (latitude, longitude, altitude, timestamps)
#     are overwritten with zeros;
#   * GPS values in XMP text are overwritten with spaces;
#   * for PNG, the checksum of each chunk is recomputed (PngChunkChecksums).
#
# Everything else (orientation, colour profile, camera make, capture time)
# is left alone.
class PhotoLocationScrubber
  # A file larger than any upload the app accepts is not read (UploadedImage
  # rejects it).
  MAX_BYTES = 25.megabytes

  GPS_IFD_TAG = 0x8825
  # Bytes per value for each TIFF field type (1 BYTE .. 12 DOUBLE).
  TYPE_SIZES = [0, 1, 1, 2, 4, 8, 1, 1, 2, 4, 8, 4, 8].freeze
  MAX_IFD_ENTRIES = 512
  MAX_VALUE_BYTES = 65_536

  EXIF_BLOCK = /Exif\x00\x00(?=II\*\x00|MM\x00\*)/n
  # A bare TIFF header with the first directory straight after it, the layout
  # every camera writes (HEIC items and WebP chunks may omit the Exif prefix).
  BARE_TIFF = /II\*\x00\x08\x00\x00\x00|MM\x00\*\x00\x00\x00\x08/n
  XMP_GPS_ATTRIBUTE = /\bexif:GPS[A-Za-z]+\s*=\s*(?<quote>["'])(?<value>[^"']*)\k<quote>/n
  XMP_GPS_ELEMENT = %r{<exif:GPS[A-Za-z]+>(?<value>[^<]*)</exif:GPS[A-Za-z]+>}n

  # Scrubs the file at `path` in place. Returns :scrubbed or :unchanged.
  def self.scrub_file!(path)
    return :unchanged if File.size(path) > MAX_BYTES

    data = File.binread(path)
    scrubbed = scrub(data)
    return :unchanged if scrubbed.equal?(data)

    File.open(path, 'r+b') { |file| file.write(scrubbed) }
    :scrubbed
  end

  # Returns `data` itself when there is nothing to remove, otherwise a
  # scrubbed copy of the same length.
  def self.scrub(data)
    data = data.b unless data.encoding == Encoding::BINARY
    edits = new(data).edits
    return data if edits.empty?

    scrubbed = data.dup
    edits.each { |offset, bytes| scrubbed[offset, bytes.bytesize] = bytes }
    PngChunkChecksums.repair(scrubbed)
  end

  def initialize(data)
    @data = data
    @edits = {}
  end

  # offset => replacement bytes (same length as what they replace).
  def edits
    tiff_starts.each { |start| blank_gps_directory(start) }
    blank_xmp_gps
    @edits.reject { |offset, bytes| @data[offset, bytes.bytesize] == bytes }
  end

  private

  def tiff_starts
    with_prefix = match_offsets(EXIF_BLOCK).map { |offset| offset + 6 }
    (with_prefix + match_offsets(BARE_TIFF)).uniq
  end

  def match_offsets(pattern)
    offsets = []
    @data.scan(pattern) { offsets << Regexp.last_match.begin(0) }
    offsets
  end

  def blank_gps_directory(base)
    little_endian = @data[base, 2] == 'II'
    gps_offset = gps_directory_offset(base, little_endian)
    return if gps_offset.nil?

    entries = directory_entries(gps_offset, little_endian)
    return if entries.nil?

    entries.each { |entry| blank_entry(base, entry, little_endian) }
    zero(gps_offset, 2)
  end

  # Where the first directory says the GPS directory is, or nil.
  def gps_directory_offset(base, little_endian)
    first = uint(base + 4, 4, little_endian)
    entries = first && directory_entries(base + first, little_endian)
    pointer = entries&.find { |entry| uint(entry, 2, little_endian) == GPS_IFD_TAG }
    relative = pointer && uint(pointer + 8, 4, little_endian)
    base + relative if relative&.positive?
  end

  # Offsets of a directory's 12-byte entries, or nil when what is at `offset`
  # cannot be a directory (a header look-alike inside image data).
  def directory_entries(offset, little_endian)
    count = uint(offset, 2, little_endian)
    return if count.nil? || count > MAX_IFD_ENTRIES || offset + 2 + (count * 12) > @data.bytesize

    Array.new(count) { |index| offset + 2 + (index * 12) }
  end

  # Zeros one GPS entry and, when its value is stored elsewhere in the block
  # (anything longer than four bytes: the coordinates), that value too.
  def blank_entry(base, entry, little_endian)
    size = TYPE_SIZES.fetch(uint(entry + 2, 2, little_endian), 0) * uint(entry + 4, 4, little_endian)
    zero(base + uint(entry + 8, 4, little_endian), size) if size > 4 && size <= MAX_VALUE_BYTES
    zero(entry, 12)
  end

  def blank_xmp_gps
    [XMP_GPS_ATTRIBUTE, XMP_GPS_ELEMENT].each do |pattern|
      @data.scan(pattern) do
        match = Regexp.last_match
        @edits[match.begin(:value)] = ' ' * match[:value].bytesize unless match[:value].empty?
      end
    end
  end

  def zero(offset, length)
    return if offset.negative? || offset + length > @data.bytesize

    @edits[offset] = "\x00".b * length
  end

  def uint(offset, bytes, little_endian)
    return if offset.negative? || offset + bytes > @data.bytesize

    format = if bytes == 2
               little_endian ? 'v' : 'n'
             else
               little_endian ? 'V' : 'N'
             end
    @data[offset, bytes].unpack1(format)
  end
end

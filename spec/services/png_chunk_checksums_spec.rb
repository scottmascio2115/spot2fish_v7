# frozen_string_literal: true

require 'rails_helper'
require 'zlib'

# PngChunkChecksums rewrites each PNG chunk's CRC after its data was changed
# in place (PhotoLocationScrubber blanking GPS text). The PNGs below are built
# from bytes so each example shows its input: signature, then chunks of
# length (4 bytes, big-endian), type (4), data, CRC of type + data (4).
RSpec.describe PngChunkChecksums do
  let(:signature) { "\x89PNG\r\n\x1A\n".b }

  def chunk(type, data, crc: nil)
    type = type.b
    data = data.b
    [data.bytesize].pack('N') + type + data + [crc || Zlib.crc32(type + data)].pack('N')
  end

  # A 1x1 8-bit greyscale image, plus a text chunk standing in for XMP.
  def png(text: 'exif:GPSLatitude 27,7.4N', text_crc: nil)
    ihdr = [1, 1, 8, 0, 0, 0, 0].pack('NNCCCCC')
    idat = Zlib::Deflate.deflate("\x00\x7F".b)
    signature + chunk('IHDR', ihdr) + chunk('tEXt', "Comment\x00#{text}", crc: text_crc) +
      chunk('IDAT', idat) + chunk('IEND', '')
  end

  # [type, data, stored crc] for every whole chunk.
  def chunks(data)
    io = StringIO.new(data.b)
    io.read(8)
    found = []
    while (chunk = next_chunk(io))
      found << chunk
    end
    found
  end

  # [type, data, stored crc] of the chunk at the reader's position, or nil
  # when no whole chunk starts there.
  def next_chunk(io)
    header = io.read(8).to_s
    return if header.bytesize < 8

    length, type = header.unpack('Na4')
    body = io.read(length + 4).to_s
    [type, body[0, length], body[length, 4].unpack1('N')] if body.bytesize == length + 4
  end

  it 'returns non-PNG data unchanged' do
    ["\xFF\xD8\xFF\xE0JFIF jpeg bytes".b, ''.b, "\x89PNG\r\n".b, 'GIF89a'.b,
     "x\x89PNG\r\n\x1A\n".b + chunk('IEND', '')].each do |input|
      original = input.dup
      result = described_class.repair(input)

      expect(result).to equal(input)
      expect(result).to eq(original)
      expect(result.bytes).to eq(original.bytes)
    end
  end

  it 'rewrites each chunk CRC after an in-place edit' do
    original = png
    edited = original.dup
    start = edited.index('27,7.4N')
    edited[start, 7] = ' ' * 7
    stale = edited.dup

    result = described_class.repair(edited)

    expect(result).to equal(edited)
    expect(result.bytesize).to eq(original.bytesize)
    expect(chunks(stale).map(&:first)).to eq(%w[IHDR tEXt IDAT IEND])
    expect(chunks(stale).count { |type, data, crc| crc != Zlib.crc32(type + data) }).to eq(1)
    chunks(result).each do |type, data, crc|
      expect(crc).to eq(Zlib.crc32(type + data)), "#{type} CRC was not repaired"
    end
    # Only the four CRC bytes of the edited tEXt chunk differ from the stale input.
    changed = stale.bytes.each_index.reject { |index| stale.getbyte(index) == result.getbyte(index) }
    text_crc_at = stale.index('IDAT') - 4 - 4
    expect(changed).to all(be_between(text_crc_at, text_crc_at + 3))
    expect(changed).not_to be_empty
    expect(result).to eq(png(text: 'exif:GPSLatitude        '))
  end

  it 'leaves a valid PNG identical' do
    input = png.dup
    original = input.dup

    result = described_class.repair(input)

    expect(result).to equal(input)
    expect(result).to eq(original)
    expect(described_class.repair(Rails.root.join('spec/fixtures/files/sample.png').binread))
      .to eq(Rails.root.join('spec/fixtures/files/sample.png').binread)
  end

  it 'repairs whole chunks and leaves a truncated tail untouched' do
    # The tEXt CRC is wrong; the last chunk says it holds 100 bytes but only 5 follow.
    tail = [100].pack('N') + 'IDAT'.b + 'short'.b
    input = signature + chunk('IHDR', [1, 1, 8, 0, 0, 0, 0].pack('NNCCCCC')) +
            chunk('tEXt', "Comment\x00edited", crc: 0) + tail
    whole = input.bytesize - tail.bytesize

    result = nil
    expect { result = described_class.repair(input) }.not_to raise_error

    expect(result.bytesize).to eq(input.bytesize)
    expect(chunks(result).size).to eq(2)
    chunks(result).each { |type, data, crc| expect(crc).to eq(Zlib.crc32(type + data)) }
    expect(result.byteslice(whole, tail.bytesize)).to eq(tail)

    # A tail shorter than a chunk header (fewer than 12 bytes) is left alone too.
    stub = signature + chunk('IEND', '', crc: 0) + "\x00\x00".b
    repaired = described_class.repair(stub.dup)
    expect(repaired).to eq(signature + chunk('IEND', '') + "\x00\x00".b)

    # A signature with nothing after it.
    expect(described_class.repair(signature.dup)).to eq(signature)
  end

  it 'a scrubbed fixture PNG still decodes at its original size' do
    original = Rails.root.join('spec/fixtures/files/gps.png').binread
    before = MiniMagick::Image.read(original)
    expect(original).to match(%r{<exif:GPSLatitude>[0-9,.]+[NS]</exif:GPSLatitude>}n)

    Tempfile.create(%w[gps .png], binmode: true) do |file|
      file.write(original)
      file.flush

      expect(PhotoLocationScrubber.scrub_file!(file.path)).to eq(:scrubbed)

      scrubbed = File.binread(file.path)
      after = MiniMagick::Image.open(file.path)
      expect(after.type).to eq('PNG')
      expect(after.dimensions).to eq(before.dimensions)
      expect(after).to be_valid
      expect(chunks(scrubbed)).not_to be_empty
      chunks(scrubbed).each { |type, data, crc| expect(crc).to eq(Zlib.crc32(type + data)) }
      expect(scrubbed).not_to match(%r{<exif:GPS[A-Za-z]+>[^<]*[0-9NSEW][^<]*</exif:GPS[A-Za-z]+>}n)
      expect(scrubbed).not_to match(/exif:GPS[A-Za-z]+\s*=\s*["'][^"']*[0-9][^"']*["']/n)
    end
  end

  # QA (S2F-127): a length field far past the end of the data (as in a file cut
  # off mid-upload, or a hostile one) must not raise or allocate, and must
  # leave the bytes alone; an empty chunk in the middle is still repaired.
  it 'survives an absurd chunk length and repairs zero-length chunks mid-stream' do
    absurd = signature + [0xFFFFFFFF].pack('N') + 'IDAT'.b + 'abcdefgh'.b
    expect(described_class.repair(absurd.dup)).to eq(absurd)

    stale = signature + chunk('IEND', '', crc: 1) + chunk('tEXt', "a\x00b", crc: 2) + chunk('IEND', '', crc: 3)
    repaired = described_class.repair(stale.dup)
    expect(repaired.bytesize).to eq(stale.bytesize)
    expect(chunks(repaired).map(&:first)).to eq(%w[IEND tEXt IEND])
    chunks(repaired).each { |type, data, crc| expect(crc).to eq(Zlib.crc32(type + data)) }
  end

  it 'leaves data that does not start with the signature alone, even when a chunk follows' do
    input = "\xFF\xD8\xFF\xE1JPEG".b + chunk('tEXt', 'stale', crc: 0)
    original = input.dup

    expect(described_class.repair(input)).to eq(original)
  end

  it 'leaves a last chunk alone when one byte of its CRC is missing' do
    whole = signature + chunk('IHDR', [1, 1, 8, 0, 0, 0, 0].pack('NNCCCCC')) + chunk('tEXt', 'edited', crc: 0)
    short = whole.byteslice(0, whole.bytesize - 1)

    result = described_class.repair(short.dup)

    expect(result.bytesize).to eq(short.bytesize)
    expect(result.byteslice(-3, 3)).to eq("\x00\x00\x00".b)
  end
end

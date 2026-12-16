# frozen_string_literal: true

require 'rails_helper'

# Guards the committed image fixtures the photo specs upload.
#
# spec/fixtures/files/sample.png is the "normal photo": a real 16x16, 8-bit
# RGBA PNG (one red pixel on a translucent blue canvas, so a decoder that
# returns a flat colour cannot pass by accident), with no metadata chunks.
# Rebuild it with:
#
#   convert -size 16x16 xc:'rgba(70,130,180,0.8)' -fill red -draw 'point 3,3' -strip \
#     -define png:exclude-chunks=date,time -define png:color-type=6 PNG32:spec/fixtures/files/sample.png
#
# spec/fixtures/files/corrupt.png is the old sample.png, kept byte for byte:
# a valid PNG signature and IHDR, but an IDAT with a bad CRC and a truncated
# zlib stream. Only the specs that test an unreadable image use it.
RSpec.describe 'Photo fixtures' do
  def fixture(name)
    file_fixture(name).binread
  end

  # [type, data, stored CRC] for each chunk after the signature. A chunk that
  # runs past the end of the file is listed as "<type> (truncated)".
  def chunks(bytes)
    list = []
    offset = png_signature.bytesize
    offset = read_chunk(bytes, offset, list) while offset && offset < bytes.bytesize
    list
  end

  # Appends the chunk at `offset` to `list`; returns the next offset, or nil.
  def read_chunk(bytes, offset, list)
    length = bytes.byteslice(offset, 4).unpack1('N')
    type = bytes.byteslice(offset + 4, 4)
    data = bytes.byteslice(offset + 8, length)
    crc = bytes.byteslice(offset + 8 + length, 4).to_s
    if crc.bytesize < 4
      list << ["#{type} (truncated)", data, nil]
      return
    end

    list << [type, data, crc.unpack1('N')]
    offset + 12 + length
  end

  let(:png_signature) { "\x89PNG\r\n\x1A\n".b }
  let(:sample) { fixture('sample.png') }

  it 'sample.png decodes to a 16x16 image and converts to JPEG' do
    image = MiniMagick::Image.read(sample)
    expect([image.type, image.width, image.height]).to eq(['PNG', 16, 16])
    expect(image['%[pixel:p{3,3}]']).not_to eq(image['%[pixel:p{0,0}]'])

    image.format('jpeg')
    jpeg = image.to_blob
    expect(jpeg.byteslice(0, 3).bytes).to eq([0xFF, 0xD8, 0xFF])
    expect(MiniMagick::Image.read(jpeg).dimensions).to eq([16, 16])
  end

  it 'sample.png holds only IHDR, IDAT and IEND, each with a valid CRC' do
    expect(sample.byteslice(0, 8)).to eq(png_signature)
    found = chunks(sample)

    expect(found.map(&:first)).to eq(%w[IHDR IDAT IEND])
    found.each do |type, data, crc|
      expect(crc).to eq(Zlib.crc32(type + data)), "#{type} has a bad CRC"
    end
    width, height, depth, colour_type = found.first[1].unpack('NNCC')
    expect([width, height, depth, colour_type]).to eq([16, 16, 8, 6])
  end

  it 'sample.png is over the 50-byte limit the size spec stubs and under 1 KB' do
    expect(sample.bytesize).to be_between(51, 1024)
  end

  it 'corrupt.png has a PNG signature but ImageMagick cannot read it' do
    corrupt = fixture('corrupt.png')

    expect(corrupt.byteslice(0, 8)).to eq(png_signature)
    expect(Marcel::MimeType.for(StringIO.new(corrupt))).to eq('image/png')
    expect { MiniMagick::Image.read(corrupt).width }.to raise_error(MiniMagick::Error)
  end
end

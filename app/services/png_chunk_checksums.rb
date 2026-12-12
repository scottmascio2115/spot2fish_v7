# frozen_string_literal: true

require 'zlib'

# Every chunk of a PNG ends with a CRC of its type and data. After bytes
# inside a chunk have been changed, `repair` rewrites those CRCs in place so
# decoders still accept the file. Data that is not a PNG is returned as is.
module PngChunkChecksums
  SIGNATURE = "\x89PNG\r\n\x1A\n".b

  module_function

  def repair(data)
    return data unless data.start_with?(SIGNATURE)

    offset = SIGNATURE.bytesize
    while (length = chunk_length(data, offset))
      data[offset + 8 + length, 4] = [Zlib.crc32(data[offset + 4, 4 + length])].pack('N')
      offset += 12 + length
    end
    data
  end

  # Length of the data in the chunk at `offset`, or nil when no whole chunk
  # starts there.
  def chunk_length(data, offset)
    return if offset + 12 > data.bytesize

    length = data[offset, 4].unpack1('N')
    length if offset + 12 + length <= data.bytesize
  end
end

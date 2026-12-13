# frozen_string_literal: true

require 'tmpdir'

# Real images generated at test time with ImageMagick, for specs where the
# bytes must decode (photo moderation transcodes every image before it is
# sent). Large images are never committed: they are made here into a tmp dir.
# Random noise compresses badly, so a 6000 x 4000 PNG is well over 4 MB.
module TestImages
  module_function

  # PNG bytes of the given size: flat colour by default, random noise with
  # `noise: true`.
  def png(width: 64, height: 48, noise: false)
    Dir.mktmpdir('test-image') do |dir|
      path = File.join(dir, 'image.png')
      MiniMagick::Tool.new('convert') do |convert|
        convert.size("#{width}x#{height}")
        convert << (noise ? 'xc:' : 'xc:steelblue')
        convert.merge!(['+noise', 'Random']) if noise
        convert << path
      end
      File.binread(path)
    end
  end

  # [width, height] of encoded image bytes.
  def dimensions(bytes)
    image = MiniMagick::Image.read(bytes)
    [image.width, image.height]
  end

  def jpeg?(bytes)
    bytes.byteslice(0, 3).bytes == [0xFF, 0xD8, 0xFF]
  end
end

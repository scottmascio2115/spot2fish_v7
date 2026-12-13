# frozen_string_literal: true

require 'tmpdir'

# Real images generated at test time with ImageMagick, for specs where the
# bytes must decode (photo moderation transcodes every image before it is
# sent). Large images are never committed: they are made here into a tmp dir.
module TestImages
  # Noise is drawn at 1/NOISE_BLOCK of the size and scaled up (4 x 4 pixel
  # blocks), so a 6000 x 4000 PNG is about 6 MB: over Azure's 4 MB, under the
  # 25 MB upload limit, and made in about a second.
  NOISE_BLOCK = 4

  module_function

  # 8-bit PNG bytes of the given size: flat colour by default, random noise
  # with `noise: true`.
  def png(width: 64, height: 48, noise: false)
    Dir.mktmpdir('test-image') do |dir|
      path = File.join(dir, 'image.png')
      MiniMagick::Tool.new('convert') do |convert|
        noise ? noise_canvas(convert, width, height) : convert.size("#{width}x#{height}") << 'xc:steelblue'
        convert.depth(8) << path
      end
      File.binread(path)
    end
  end

  # An animated GIF with `frames` frames of different colours.
  def gif(frames: 3)
    Dir.mktmpdir('test-image') do |dir|
      path = File.join(dir, 'image.gif')
      MiniMagick::Tool.new('convert') do |convert|
        convert.size('32x32')
        %w[red green blue yellow].first(frames).each { |colour| convert << "xc:#{colour}" }
        convert << path
      end
      File.binread(path)
    end
  end

  def noise_canvas(convert, width, height)
    convert.size("#{width / NOISE_BLOCK}x#{height / NOISE_BLOCK}") << 'xc:'
    convert.merge!(['+noise', 'Random'])
    convert.scale("#{width}x#{height}!")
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

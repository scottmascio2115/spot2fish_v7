# frozen_string_literal: true

# Proves photo handling works with the system libraries the Heroku stack image
# ships (ImageMagick and its JPEG, PNG and HEIF delegates). The gems are the
# same everywhere; the libraries are not, and a CI runner with apt-installed
# ImageMagick says nothing about the stack image.
#
# Run INSIDE the image the buildpacks produced, in production mode, by the
# "Heroku build" workflow (.github/workflows/heroku-build.yml):
#
#   bundle exec rails runner script/heroku_image/image_processing_check.rb
#
# It drives the code path an upload takes in the app, once per format:
#
#   attach to a model  -> Active Storage sniffs the content type (Marcel)
#   analyze            -> ImageMagick reads the dimensions (what AnalyzeJob does)
#   display            -> ApplicationHelper#web_image, which serves JPEG and PNG
#                         as uploaded and transcodes HEIC/HEIF to a JPEG variant
#                         (post and catch photos at 1600px, avatars at 3x size)
#
# The JPEG and PNG fixtures are drawn here with ImageMagick; the HEIC one is
# encoded here too when the stack can encode HEVC, otherwise the repo's own
# tiny spec/fixtures/files/sample.heic is used. Like
# spec/storage/production_round_trip.rb it refuses to run against anything but
# the storage emulator named in AZURE_STORAGE_BLOB_HOST.
require 'tmpdir'

def check(label)
  result = yield
  abort("FAILED: #{label}") unless result
  puts "ok: #{label}"
  result
end

service = ActiveStorage::Blob.service
emulator = ENV.fetch('AZURE_STORAGE_BLOB_HOST')
target = service.respond_to?(:client) ? service.client.generate_uri('probe').to_s : service.class.name
unless Rails.env.production? && target.start_with?("#{emulator}/") && !target.include?('core.windows.net')
  abort("Refusing to run: expected production mode against #{emulator}, got #{Rails.env} against #{target}")
end

check('production transcodes with mini_magick') { ActiveStorage.variant_processor == :mini_magick }
puts "ImageMagick: #{MiniMagick.cli_version} (mini_magick #{MiniMagick::VERSION}, " \
     "image_processing #{ImageProcessing::VERSION})"
formats = MiniMagick.identify { |identify| identify.list('format') }
%w[JPEG PNG HEIC].each do |format|
  line = formats.lines.find { |l| l.match?(/^\s*#{format}\*?\s/) }.to_s.strip
  puts "  #{line.presence || "#{format}: not listed"}"
  check("the stack's ImageMagick can read #{format}") { line.match?(/\s+r[w-][+-]\s/) }
end

WIDTH = 640
HEIGHT = 480
dir = Dir.mktmpdir('image-check')
draw = lambda do |name|
  path = File.join(dir, name)
  MiniMagick.convert do |convert|
    convert.size("#{WIDTH}x#{HEIGHT}")
    convert << 'gradient:#0b6e99-#f2a65a'
    convert << path
  end
  path
end

fixtures = { 'image/jpeg' => draw.call('photo.jpg'), 'image/png' => draw.call('photo.png') }
heic_size = [WIDTH, HEIGHT]
begin
  fixtures['image/heic'] = draw.call('IMG_0001.HEIC')
  puts 'HEIC fixture: encoded in the image'
rescue MiniMagick::Error => e
  # Uploads only ever need HEIC decoded, so a stack without an HEVC encoder is
  # fine; fall back to the committed fixture.
  puts "HEIC fixture: the stack cannot encode HEIC (#{e.message.lines.last.to_s.strip}); using the repo fixture"
  fixtures['image/heic'] = Rails.root.join('spec/fixtures/files/sample.heic').to_s
  heic_size = nil
end

helpers = ApplicationController.helpers
user = User.new(email: "image-check-#{SecureRandom.hex(4)}@example.test", password: SecureRandom.hex(16),
                agreed_to_terms: true, birthdate: Date.new(1990, 1, 1))
user.skip_confirmation!
user.save!

jpeg_dimensions = lambda do |bytes|
  abort('FAILED: the output is not a JPEG') unless bytes.b.start_with?("\xFF\xD8\xFF".b)
  MiniMagick::Image.read(bytes).dimensions
end

begin
  # One straight run per format; splitting it up would only hide the sequence.
  fixtures.each do |content_type, path| # rubocop:disable Metrics/BlockLength -- one straight run per format; splitting it would only hide the sequence
    name = File.basename(path)
    bytes = File.binread(path)
    puts "\n== #{content_type} (#{name}, #{bytes.bytesize} bytes)"

    post = user.posts.create!(body: 'image check', photo: { io: StringIO.new(bytes), filename: name })
    user.avatar.attach(io: StringIO.new(bytes), filename: name)
    photo = post.photo
    check("the upload is recognised as #{content_type}") do
      photo.content_type == content_type && user.avatar.content_type == content_type
    end
    check('the stored file is the uploaded bytes') { photo.download == bytes }

    photo.blob.analyze
    size = [photo.blob.metadata['width'], photo.blob.metadata['height']]
    expected = content_type == 'image/heic' ? heic_size : [WIDTH, HEIGHT]
    check("ImageMagick reads its dimensions (#{size.join('x')})") do
      expected ? size == expected : size.all? { |side| side.to_i.positive? }
    end

    shown = helpers.web_image(photo, resize_to_limit: [1600, 1600])
    avatar = helpers.web_image(user.avatar, resize_to_limit: [144, 144])
    if content_type == 'image/heic'
      check('a post photo is shown as a JPEG variant no larger than 1600px') do
        width, height = jpeg_dimensions.call(shown.processed.download)
        shown.processed.content_type == 'image/jpeg' && [width, height] == size
      end
      check('an avatar is shown as a JPEG variant no larger than 144px') do
        width, height = jpeg_dimensions.call(avatar.processed.download)
        [width, height].max <= 144 && [width, height].max == [size.max, 144].min
      end
      check('the variant is served from storage') { service.exist?(shown.processed.key) }
    else
      check('it is shown as uploaded, with no processing') { shown == photo && avatar == user.avatar }
      # Not a path the app takes today (only HEIC/HEIF is transcoded), but it
      # proves the JPEG and PNG delegates of the stack's ImageMagick end to end.
      check('the stack can decode, resize and re-encode it') do
        resized = photo.variant(resize_to_limit: [200, 200]).processed
        resized.content_type == content_type && MiniMagick::Image.read(resized.download).dimensions == [200, 150]
      end
    end
  end
ensure
  user.posts.each { |post| post.photo.purge }
  user.avatar.purge
  user.destroy
  FileUtils.remove_entry(dir)
end

puts "\nImage processing on the stack image passed"

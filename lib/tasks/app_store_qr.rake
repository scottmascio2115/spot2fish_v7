# frozen_string_literal: true

namespace :assets do
  desc 'Generate the committed App Store QR-code PNG the iOS-announcement email ' \
       'embeds. Idempotent — skips if the file exists; set FORCE=1 to regenerate.'
  task app_store_qr: :environment do
    require 'rqrcode'

    url  = 'https://apps.apple.com/app/id1014977861'
    path = Rails.root.join('app/assets/images/app_store_qr.png')
    force = ENV['FORCE'].present?

    if path.exist? && !force
      puts "  Keeping existing #{path.basename} (FORCE=1 to regenerate)"
      next
    end

    # High error correction + a generous quiet zone so the code stays scannable
    # even when an email client scales or lightly compresses the inline image.
    png = RQRCode::QRCode.new(url, level: :h).as_png(size: 600, border_modules: 4)
    path.binwrite(png.to_s)

    puts "Wrote #{path} (encodes #{url})"
  end
end

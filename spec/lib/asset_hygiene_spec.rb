# frozen_string_literal: true

require 'rails_helper'

# Static asset hygiene: what ships under /assets and /public is used and small.
# (What a page actually requests, and how images are sized and lazy-loaded, is
# checked in a browser: e2e/gates/page_hygiene.spec.ts, performance.spec.ts.)
RSpec.describe 'Shipped assets' do
  images = Rails.root.glob('{app/assets/images,public}/**/*.{png,jpg,jpeg,gif,webp,svg,ico}')
  # Blog posts (content/blog/*.md) show their screenshots from public/blog/.
  sources = Rails.root.glob('{app,config,lib}/**/*.{rb,erb,scss,js,yml,json}')
                 .reject { |file| file.to_s.include?('app/assets/builds/') } + Rails.root.glob('content/**/*.md')
  # Requested by browsers and devices by convention, never named in the source.
  conventional = %w[favicon.ico icon.png icon.svg apple-touch-icon.png apple-touch-icon-precomposed.png].freeze
  max_image_bytes = 100_000
  font_notes = %w[.txt .md].freeze

  it 'finds the images' do
    expect(images.size).to be > 10
  end

  it 'ships no image larger than 100 kB' do
    heavy = images.select { |image| image.size > max_image_bytes }
    expect(heavy.map { |image| "#{image.relative_path_from(Rails.root)} (#{image.size / 1000} kB)" }).to eq([])
  end

  it 'ships no image that nothing refers to' do
    corpus = sources.map(&:read).join("\n")
    # A file is used when its name, or its name without the extension (the
    # preset avatars are listed that way), appears in the source.
    unused = images.reject do |image|
      conventional.include?(image.basename.to_s) ||
        corpus.include?(image.basename.to_s) || corpus.include?(image.basename('.*').to_s)
    end
    expect(unused.map { |image| image.relative_path_from(Rails.root).to_s }).to eq([])
  end

  it 'ships fonts as WOFF2 only, each referenced by the stylesheet' do
    fonts = Rails.root.glob('app/assets/fonts/*').reject { |file| font_notes.include?(file.extname) }
    expect(fonts.map(&:extname).uniq).to eq(['.woff2'])
    scss = Rails.root.join('app/assets/stylesheets/base/_fonts.scss').read
    # Roboto's files are named by a Sass loop: roboto-<subset>.woff2.
    unreferenced = fonts.reject do |font|
      scss.include?(font.basename.to_s) || (font.basename.to_s.start_with?('roboto-') && scss.include?("url('roboto-"))
    end
    expect(unreferenced.map { |font| font.basename.to_s }).to eq([])
  end
end

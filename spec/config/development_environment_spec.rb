# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'config/environments/development.rb' do
  # The Rails default (:vips) needs a gem that is not bundled, so a HEIC photo or
  # a shared catch's photo would raise instead of showing.
  it 'makes image variants with mini_magick, as production does' do
    script = <<~RUBY
      { "processor" => ActiveStorage.variant_processor,
        "transformer" => ActiveStorage.variant_transformer.to_s }
    RUBY

    expect(BootProbe.read(rails_env: 'development', script: script, test_database_url: true))
      .to eq('processor' => 'mini_magick', 'transformer' => 'ActiveStorage::Transformers::ImageMagick')
  end
end

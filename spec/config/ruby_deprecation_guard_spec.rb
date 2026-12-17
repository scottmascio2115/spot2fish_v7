# frozen_string_literal: true

require 'rails_helper'

# spec/support/ruby_deprecation_guard.rb turns Ruby's own deprecation warnings
# into errors when they point at our code, so a Ruby upgrade (S2F-075) cannot
# leave a warning behind that becomes an error on the next Ruby. Gems are not
# ours to fix, so their warnings pass through untouched.
RSpec.describe 'Ruby deprecation guard' do
  it 'is loaded with deprecation warnings switched on' do
    expect(Warning[:deprecated]).to be(true)
    expect(Warning.singleton_class.ancestors).to include(RubyDeprecationGuard)
  end

  it 'raises on a deprecated-category warning located in app code' do
    message = "#{Rails.root.join('app/models/spot.rb')}:12: warning: something is deprecated\n"

    expect { Warning.warn(message, category: :deprecated) }
      .to raise_error(RubyDeprecationGuard::DeprecatedInOurCode, %r{app/models/spot\.rb:12})
  end

  it 'ignores one located in a gem path' do
    gem_path = File.join(Gem.dir, 'gems/somegem-1.0/lib/somegem.rb')

    expect { Warning.warn("#{gem_path}:3: warning: old API\n", category: :deprecated) }
      .to output(/old API/).to_stderr
  end

  it 'ignores one located under vendor/ in the app' do
    vendored = Rails.root.join('vendor/bundle/ruby/3.4.0/gems/x-1/lib/x.rb')

    expect { Warning.warn("#{vendored}:1: warning: old API\n", category: :deprecated) }
      .to output(/old API/).to_stderr
  end

  it 'passes other categories through even from app code' do
    message = "#{Rails.root.join('app/models/spot.rb')}:1: warning: method redefined\n"

    expect { Warning.warn(message) }.to output(/method redefined/).to_stderr
    expect { Warning.warn(message, category: :experimental) }.to output(/method redefined/).to_stderr
  end

  it 'raises for the real thing: a deprecated construct in a file under Rails.root' do
    Dir.mktmpdir('deprecation', Rails.root.join('tmp')) do |dir|
      file = File.join(dir, 'chilled.rb')
      # No magic comment: mutating a literal string warns (deprecated) on Ruby 3.4.
      File.write(file, "s = 'abc'\ns << 'd'\n")

      expect { load file }.to raise_error(RubyDeprecationGuard::DeprecatedInOurCode, /chilled\.rb:2/)
    end
  end

  # QA (S2F-075): the boundaries of "our code".
  it 'raises for our other directories too (spec/, script/, bin/)' do
    %w[spec/models/spot_spec.rb script/runtime_smoke.rb bin/risk-score].each do |rel|
      expect { Warning.warn("#{Rails.root.join(rel)}:7: warning: x is deprecated\n", category: :deprecated) }
        .to raise_error(RubyDeprecationGuard::DeprecatedInOurCode, /#{Regexp.escape(rel)}:7/)
    end
  end

  it 'ignores a sibling directory that only shares the root path as a prefix' do
    sibling = "#{Rails.root}-gems/lib/x.rb"

    expect { Warning.warn("#{sibling}:1: warning: old API\n", category: :deprecated) }
      .to output(/old API/).to_stderr
  end

  it 'passes through a deprecated warning that names no file location' do
    expect { Warning.warn("warning: old API with no location\n", category: :deprecated) }
      .to output(/no location/).to_stderr
  end
end

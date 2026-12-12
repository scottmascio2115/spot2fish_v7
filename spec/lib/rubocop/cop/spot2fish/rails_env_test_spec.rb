# frozen_string_literal: true

require_relative 'cop_helper'

RSpec.describe RuboCop::Cop::Spot2fish::RailsEnvTest, :config do
  it 'flags every spelling of "am I under test?"' do
    expect_offense(<<~RUBY)
      return if Rails.env.test?
                ^^^^^^^^^^^^^^^ No test-only branches in app code. Read a `config.x` setting that config/environments/test.rb sets.
      enabled = !::Rails.env.test?
                 ^^^^^^^^^^^^^^^^^ No test-only branches in app code. Read a `config.x` setting that config/environments/test.rb sets.
      skip if Rails.env == 'test'
              ^^^^^^^^^^^^^^^^^^^ No test-only branches in app code. Read a `config.x` setting that config/environments/test.rb sets.
    RUBY
  end

  it 'accepts other environments and config lookups' do
    expect_no_offenses(<<~RUBY)
      Rails.env.production?
      Rails.env.development?
      Rails.configuration.x.engagement_mail
    RUBY
  end
end

# frozen_string_literal: true

# Loads RuboCop's own spec support for the house cops. No Rails: these specs
# parse snippets of Ruby and nothing else.
require 'rubocop'
require 'rubocop/rspec/support'
require_relative '../../../../../lib/rubocop/spot2fish'

RSpec.configure do |config|
  config.include RuboCop::RSpec::ExpectOffense, :config
end

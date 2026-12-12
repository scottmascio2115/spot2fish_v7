# frozen_string_literal: true

# House cops, loaded by .rubocop.yml and .erb_lint.yml. Each one enforces a
# principle in docs/engineering_principles.md. This folder is tooling, not app
# code: config/application.rb keeps it out of Rails autoloading.
require 'rubocop'

Dir[File.join(__dir__, 'cop', 'spot2fish', '*.rb')].each { |file| require file }

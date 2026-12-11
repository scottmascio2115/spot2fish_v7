# frozen_string_literal: true

# Gives a checkout of an old release a throwaway credentials file so it can boot
# in production mode without the real master key.
#
# The release that production ran before Rails 8.1 read its Azure storage
# settings from the encrypted credentials only (no environment fallback), and
# Active Storage builds the configured service at boot, so without them the app
# does not start. This writes a NEW credentials file, encrypted with a key
# generated on the spot, that holds nothing but placeholders. No real secret is
# read or needed, and nothing is ever sent to the placeholder account.
#
#   cd <old release checkout> && bundle exec ruby <this file>
#
# Refuses to run when a master key is already present, so it can never replace
# real credentials.

require 'active_support'
require 'active_support/encrypted_configuration'
require 'fileutils'

abort 'config/master.key exists: refusing to replace real credentials' if File.exist?('config/master.key')
abort 'RAILS_MASTER_KEY is set: refusing to replace real credentials' if ENV['RAILS_MASTER_KEY']
abort 'run this from the root of a Rails checkout' unless File.exist?('config/application.rb')

key = ActiveSupport::EncryptedConfiguration.generate_key
File.write('config/master.key', key, perm: 0o600)
FileUtils.rm_f('config/credentials.yml.enc')
ActiveSupport::EncryptedConfiguration.new(
  config_path: 'config/credentials.yml.enc', key_path: 'config/master.key',
  env_key: 'RAILS_MASTER_KEY', raise_if_missing_key: true
).write(<<~YAML)
  azure_storage:
    storage_account_name: placeholder
    storage_access_key: cGxhY2Vob2xkZXI=
YAML
puts 'Wrote placeholder credentials (throwaway key, placeholder values only).'

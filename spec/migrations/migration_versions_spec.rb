# frozen_string_literal: true

require 'rails_helper'

# Two branches written on the same day can pick the same migration timestamp.
# Each passes on its own; once both are merged `db:migrate` raises
# ActiveRecord::DuplicateMigrationVersionError. Catch it in the suite instead.
RSpec.describe 'db/migrate' do
  it 'has no two migrations with the same version' do
    versions = Rails.root.glob('db/migrate/*.rb').map { |file| file.basename.to_s[/\A\d+/] }

    expect(versions.tally.select { |_version, files| files > 1 }.keys).to be_empty
  end
end

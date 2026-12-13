# frozen_string_literal: true

require 'rails_helper'

# S2F-015: the win-back email reaches anglers only when Scott sets
# FEATURE_WINBACK_EMAIL by hand (admins first, then on). Unset in production
# means off, so no deploy, config or script file may give it a value. Reads
# these files only.
RSpec.describe 'FEATURE_WINBACK_EMAIL default' do
  globs = %w[app.json Procfile* config/**/* bin/**/* script/**/* .github/workflows/**/*]

  def scanned_files(globs)
    globs.flat_map { |glob| Rails.root.glob(glob, File::FNM_DOTMATCH) }.select(&:file?).uniq
  end

  it 'no checked-in deploy or config file sets FEATURE_WINBACK_EMAIL' do
    files = scanned_files(globs)
    offenders = files.select { |file| file.binread.match?(/FEATURE_WINBACK_EMAIL/i) }

    expect(files.map { |file| file.relative_path_from(Rails.root).to_s })
      .to include('Procfile', 'config/recurring.yml', 'bin/verify')
    expect(offenders.map { |file| file.relative_path_from(Rails.root).to_s }).to be_empty
  end

  it 'leaves the job sending nothing in production while the variable is unset' do
    allow(FeatureFlag).to receive(:default_value).and_return('')

    expect(FeatureFlag.enabled?(:winback_email, WinbackEmailJob::ANY_ADMIN, env: {})).to be(false)
  end
end

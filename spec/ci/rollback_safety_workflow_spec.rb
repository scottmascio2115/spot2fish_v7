# frozen_string_literal: true

require 'spec_helper'
require 'yaml'

# rollback-safety.yml runs two releases' Procfile release commands, and
# storage:verify in them would call Azure with the placeholder account.
RSpec.describe 'rollback-safety.yml' do
  steps = YAML.safe_load_file(File.expand_path('../../.github/workflows/rollback-safety.yml', __dir__))
              .dig('jobs', 'rollback', 'steps')
  release_steps = steps.select { |s| s['run'].to_s.match?(/^\s*\$release\s*$/) }

  it 'runs the release command of this branch and of the old release' do
    expect(release_steps).to contain_exactly(a_hash_including('name' => /\AThis branch: /),
                                             a_hash_including('name' => /\AOld release: /))
  end

  release_steps.each do |step|
    it "switches storage:verify off in \"#{step['name']}\"" do
      expect(step['env']).to include('SKIP_STORAGE_VERIFY' => '1')
    end
  end
end

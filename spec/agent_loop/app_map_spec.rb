# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'fileutils'
require 'stringio'
require_relative '../../script/agent_loop/app_map'
require_relative '../../script/agent_loop/spec_for'

RSpec.describe AgentLoop::AppMap do
  around do |example|
    Dir.mktmpdir do |dir|
      @root = dir
      example.run
    end
  end

  def touch(*paths)
    paths.each do |p|
      FileUtils.mkdir_p(File.join(@root, File.dirname(p)))
      File.write(File.join(@root, p), '')
    end
  end

  def map_with(features)
    described_class.new(root: @root, map: { 'features' => features })
  end

  let(:spots) do
    { 'id' => 'spots', 'name' => 'Spots',
      'code' => ['app/models/spot.rb', 'app/views/spots/**'],
      'specs' => ['spec/models/spot_spec.rb', 'spec/requests/spots_*_spec.rb'],
      'skills' => ['spot-privacy'] }
  end

  describe '#check' do
    it 'passes when every watched file is claimed and every glob matches' do
      touch 'app/models/spot.rb', 'app/views/spots/index.html.erb', 'spec/models/spot_spec.rb',
            'spec/requests/spots_sharing_spec.rb'

      map = map_with([spots])

      expect(map.check).to eq(unmapped: [], dead_globs: [], duplicate_ids: [])
      expect(map).to be_ok
    end

    it 'reports a new file that no feature claims' do
      touch 'app/models/spot.rb', 'app/views/spots/index.html.erb', 'spec/models/spot_spec.rb',
            'spec/requests/spots_sharing_spec.rb', 'app/services/tide_service.rb'

      expect(map_with([spots]).check[:unmapped]).to eq(['app/services/tide_service.rb'])
    end

    it 'reports a glob that no longer matches anything' do
      touch 'app/models/spot.rb', 'app/views/spots/index.html.erb', 'spec/models/spot_spec.rb'

      expect(map_with([spots]).check[:dead_globs]).to eq([%w[spots spec/requests/spots_*_spec.rb]])
    end

    it 'reports duplicate feature ids' do
      touch 'app/models/spot.rb'
      dup = { 'id' => 'spots', 'code' => ['app/models/spot.rb'] }

      expect(map_with([dup, dup]).check[:duplicate_ids]).to eq(['spots'])
    end

    it 'ignores files outside the watched paths' do
      touch 'app/models/spot.rb', 'app/views/spots/index.html.erb', 'spec/models/spot_spec.rb',
            'spec/requests/spots_sharing_spec.rb', 'config/routes.rb', 'docs/notes.md'

      expect(map_with([spots]).check[:unmapped]).to be_empty
    end
  end

  describe '#specs_for' do
    it 'returns the owning feature specs plus changed spec files' do
      touch 'app/models/spot.rb', 'spec/models/spot_spec.rb', 'spec/requests/spots_sharing_spec.rb',
            'spec/models/other_spec.rb'

      expect(map_with([spots]).specs_for(['app/models/spot.rb', 'spec/models/other_spec.rb']))
        .to eq(%w[spec/models/other_spec.rb spec/models/spot_spec.rb spec/requests/spots_sharing_spec.rb])
    end
  end

  describe '.cli' do
    it 'exits 1 and names the file when the check fails' do
      touch 'docs/app_map.yml', 'app/models/spot.rb'
      File.write(File.join(@root, 'docs/app_map.yml'), { 'features' => [] }.to_yaml)
      out = StringIO.new

      expect(described_class.cli(['--check'], out: out, root: @root)).to eq(1)
      expect(out.string).to include('app/models/spot.rb')
    end
  end

  describe 'the real docs/app_map.yml' do
    it 'covers every file in the repository' do
      map = described_class.new(root: File.expand_path('../..', __dir__))

      expect(map.check).to eq(unmapped: [], dead_globs: [], duplicate_ids: [])
    end
  end
end

RSpec.describe AgentLoop::SpecFor do
  let(:map) do
    instance_double(AgentLoop::AppMap,
                    specs_for: %w[spec/models/spot_spec.rb spec/system/spots_spec.rb
                                  spec/javascript/controllers/map_controller.test.js e2e/smoke.spec.ts],
                    features_for: [])
  end

  it 'splits specs by runner and flags global and unmapped changes' do
    plan = described_class.new(map: map).plan(%w[app/models/spot.rb config/routes.rb app/services/new_thing.rb])

    expect(plan.rspec).to eq(%w[spec/models/spot_spec.rb spec/system/spots_spec.rb])
    expect(plan.vitest).to eq(%w[spec/javascript/controllers/map_controller.test.js])
    expect(plan.playwright).to eq(%w[e2e/smoke.spec.ts])
    expect(plan.global).to eq(%w[config/routes.rb])
    expect(plan.unmapped).to eq(%w[app/models/spot.rb app/services/new_thing.rb])
  end

  it 'drops browser specs with system: false' do
    plan = described_class.new(map: map).plan(%w[app/models/spot.rb], system: false)

    expect(plan.rspec).to eq(%w[spec/models/spot_spec.rb])
  end
end

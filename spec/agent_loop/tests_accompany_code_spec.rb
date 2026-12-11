# frozen_string_literal: true

require 'spec_helper'
require 'open3'
require 'tmpdir'
require_relative '../../script/agent_loop/tests_accompany_code'
require_relative 'diff_helpers'

RSpec.describe AgentLoop::TestsAccompanyCode do
  include DiffHelpers

  def check(files = nil, old: {}, new: {}, **bare)
    described_class::Check.new(build_diff(files || bare), old_source: old.method(:[]), new_source: new.method(:[]))
  end

  let(:model_change) { { 'app/models/spot.rb' => { added: ['  def tide = :high'] } } }

  it 'fails a behaviour change in app/ that touches no test' do
    result = check(model_change)

    expect(result).to be_failed
    expect(result.behaviour.map(&:path)).to eq(['app/models/spot.rb'])
  end

  it 'fails a behaviour change in lib/, in a view with logic and in JS' do
    %w[lib/azure_service.rb lib/tasks/spots.rake app/views/spots/show.html.erb
       app/javascript/controllers/map_controller.js].each do |path|
      expect(check(path => { added: ['<%= spot.lat %>'] })).to be_failed, path
    end
  end

  it 'passes when a spec changes with the code' do
    result = check(model_change.merge('spec/models/spot_spec.rb' => { added: ["it 'knows the tide'"] }))

    expect(result).not_to be_failed
    expect(result.tests).to eq(['spec/models/spot_spec.rb'])
  end

  it 'accepts Vitest, Playwright and iOS tests' do
    %w[spec/javascript/controllers/map_controller.test.js e2e/journeys.spec.ts
       ios/Spot2fishTests/BridgeTests.swift].each do |path|
      expect(check(model_change.merge(path => { added: ['x'] }))).not_to be_failed, path
    end
  end

  it 'does not accept a factory or support file as a test' do
    result = check(model_change.merge('spec/factories/spots.rb' => { added: ['x'] },
                                      'spec/support/azure_stub.rb' => { added: ['x'] }))

    expect(result).to be_failed
  end

  it 'does not accept a deleted or trimmed test for code that was added or edited' do
    deleted = check(model_change.merge('spec/models/spot_spec.rb' => { removed: ["it 'x'"], status: :deleted }))
    trimmed = check(model_change.merge('spec/models/spot_spec.rb' => { removed: ["it 'x'"] }))

    expect([deleted, trimmed]).to all(be_failed)
  end

  it 'accepts a deleted test when the change only removes code' do
    result = check('app/models/tide.rb' => { removed: ['class Tide; end'], status: :deleted },
                   'app/models/spot.rb' => { removed: ['  has_many :tides'] },
                   'spec/models/tide_spec.rb' => { removed: ["it 'x'"], status: :deleted })

    expect(result).not_to be_failed
  end

  it 'passes a change with nothing under app/ or lib/' do
    result = check('config/locales/en.yml' => { added: ['  hello: Hi'] }, 'docs/x.md' => { added: ['x'] },
                   'app/assets/stylesheets/a.scss' => { added: ['a { b: c }'] })

    expect(result).not_to be_failed
    expect(result.behaviour).to be_empty
  end

  describe 'what is not counted as behaviour' do
    it 'exempts a file that only moved' do
      diff = AgentLoop::Diff.new("diff --git a/app/models/a.rb b/app/models/b.rb\nsimilarity index 100%\n" \
                                 "rename from app/models/a.rb\nrename to app/models/b.rb\n")
      result = described_class::Check.new(diff, old_source: ->(_) {}, new_source: ->(_) {})

      expect(result).not_to be_failed
      expect(result.exempt.map(&:why)).to eq(['moved, content unchanged'])
    end

    it 'counts a file that moved and changed' do
      diff = AgentLoop::Diff.new("diff --git a/app/models/a.rb b/app/models/b.rb\nsimilarity index 90%\n" \
                                 "rename from app/models/a.rb\nrename to app/models/b.rb\n--- a/app/models/a.rb\n" \
                                 "+++ b/app/models/b.rb\n@@ -3 +3 @@\n-  def a = 1\n+  def a = 2\n")

      expect(described_class::Check.new(diff, old_source: ->(_) {}, new_source: ->(_) {})).to be_failed
    end

    it 'exempts comment and blank-line changes in Ruby and JS' do
      result = check('app/models/spot.rb' => { added: ['  # explains the rounding', ''], removed: ['  # old note'] },
                     'app/javascript/controllers/map_controller.js' => { added: ['  // why', ' * doc', '/* block */'] })

      expect(result).not_to be_failed
      expect(result.exempt.map(&:why).uniq).to eq(['comments and blank lines only'])
    end

    it 'counts a comment that switches a checker off' do
      ['# :nocov: cannot run', '# simplecov:disable', '# rubocop:disable Metrics/AbcSize'].each do |line|
        expect(check('app/models/spot.rb' => { added: [line] })).to be_failed, line
      end
      expect(check('app/javascript/a.js' => { added: ['/* v8 ignore next */'] })).to be_failed
    end

    it 'counts a code line that merely ends in a comment' do
      expect(check('app/models/spot.rb' => { added: ['  PRECISION = 3 # was 2'] })).to be_failed
    end

    it 'counts a JS line with code after a block comment' do
      ['/* note */ leak(spot.lat)', ' * note */ leak(spot.lat)'].each do |line|
        expect(check('app/javascript/a.js' => { added: [line] })).to be_failed, line
      end
    end

    it 'counts a text change in a view with an inline script' do
      path = 'app/views/spots/show.html.erb'
      old = { path => "<script>\n  track(false)\n</script>\n" }
      new = { path => "<script>\n  track(true)\n</script>\n" }

      expect(check({ path => { added: { 2 => 'x' }, removed: ['y'] } }, old:, new:)).to be_failed
    end

    it 'exempts a view where only the text between tags changed' do
      path = 'app/views/spots/show.html.erb'
      old = { path => "<h1 class=\"title\">Your spots</h1>\n<p><%= spot.name %> is saved.</p>\n" }
      new = { path => "<h1 class=\"title\">My spots</h1>\n<p><%= spot.name %> was saved.</p>\n" }

      result = check({ path => { added: { 1 => 'x' }, removed: ['y'] } }, old:, new:)

      expect(result).not_to be_failed
      expect(result.exempt.map(&:why)).to eq(['view text only, tags unchanged'])
    end

    it 'counts a view whose ERB or markup changed' do
      path = 'app/views/spots/show.html.erb'
      old = { path => "<p><%= spot.display_lat(current_user) %></p>\n" }

      ["<p><%= spot.lat %></p>\n",
       "<p data-controller=\"map\"><%= spot.display_lat(current_user) %></p>\n"].each do |after|
        expect(check({ path => { added: { 1 => 'x' }, removed: ['y'] } }, old:, new: { path => after })).to be_failed,
                                                                                                            after
      end
    end

    it 'counts a new view' do
      path = 'app/views/spots/new_card.html.erb'

      expect(check({ path => { added: ['<p>Hi</p>'], status: :added } }, new: { path => "<p>Hi</p>\n" })).to be_failed
    end
  end

  describe 'the report' do
    it 'states the rule and the files when it fails' do
      text = described_class.report(check(model_change))

      expect(text).to include('FAILED', '`app/models/spot.rb`', '### The rule', 'spec/**/*_spec.rb',
                              'bin/tests-accompany-code --base origin/main')
    end

    it 'does not repeat the rule when it passes' do
      text = described_class.report(check(model_change.merge('spec/models/spot_spec.rb' => { added: ['x'] })))

      expect(text).to include('ok: behaviour changed in 1 file(s) and 1 test file(s)')
      expect(text).not_to include('### The rule')
    end
  end

  describe '.cli against a real repository' do
    around do |example|
      Dir.mktmpdir('tests-accompany') do |dir|
        @root = dir
        example.run
      end
    end

    def git(*args)
      _out, err, status = Open3.capture3('git', '-C', @root, '-c', 'user.name=spec',
                                         '-c', 'user.email=spec@example.test',
                                         '-c', 'commit.gpgsign=false', *args)
      raise err unless status.success?
    end

    def write(path, content)
      FileUtils.mkdir_p(File.dirname(File.join(@root, path)))
      File.write(File.join(@root, path), content)
    end

    def commit(message)
      git('add', '.')
      git('commit', '-q', '-m', message)
    end

    def run_cli
      out = StringIO.new
      [described_class.cli(['--root', @root, '--base', 'base'], out:, err: StringIO.new), out.string]
    end

    before do
      git('init', '-q', '-b', 'main')
      write('app/models/spot.rb', "class Spot\n  def a = 1\nend\n")
      write('app/views/spots/show.html.erb', "<h1>Your spots</h1>\n<%= render @spots %>\n")
      commit('base')
      git('branch', 'base')
    end

    it 'exits 1 for code without a test and 0 once a spec is committed with it' do
      write('app/models/spot.rb', "class Spot\n  def a = 2\nend\n")
      commit('change behaviour')
      expect(run_cli.first).to eq(1)

      write('spec/models/spot_spec.rb', "RSpec.describe Spot\n")
      commit('add the spec')
      expect(run_cli.first).to eq(0)
    end

    it 'exits 0 for a copy change in a view, read from the two commits' do
      write('app/views/spots/show.html.erb', "<h1>My spots</h1>\n<%= render @spots %>\n")
      commit('copy')

      status, out = run_cli

      expect(status).to eq(0)
      expect(out).to include('view text only, tags unchanged')
    end
  end
end

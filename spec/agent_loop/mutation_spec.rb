# frozen_string_literal: true

require 'spec_helper'
require_relative '../../script/agent_loop/mutation_runner'
require_relative '../../script/agent_loop/voice'
require_relative '../coverage/floor'
require 'stringio'
require 'tmpdir'

RSpec.describe AgentLoop::Mutation do
  def mutants(source)
    AgentLoop::Mutation::Mutator.mutants(source)
  end

  # { id => mutated source } for the mutants of one operator.
  def mutated(source, operator)
    mutants(source).select { |mutant| mutant.operator == operator }.to_h { |mutant| [mutant.id, mutant.apply(source)] }
  end

  describe described_class::Mutator do
    it 'flips comparisons to their boundary or opposite' do
      source = "def cap?(used)\n  used >= LIMIT\nend\n"

      expect(mutated(source, 'flip comparison')).to eq(
        '#cap?: flip comparison: `used >= LIMIT`: >= -> >' => "def cap?(used)\n  used > LIMIT\nend\n"
      )
      expect(mutated('a == b', 'flip comparison').values).to eq(['a != b'])
      expect(mutated('a < b', 'flip comparison').values).to eq(['a <= b'])
    end

    it 'negates the condition of if, unless, ternaries and modifiers' do
      expect(mutated("if a\n  b\nend", 'negate condition').values).to eq(["if !(a)\n  b\nend"])
      expect(mutated('a ? b : c', 'negate condition').values).to eq(['!(a) ? b : c'])
      expect(mutated('b unless a', 'negate condition').values).to eq(['b unless !(a)'])
    end

    it 'removes guard clauses, and only guard clauses' do
      source = "def show\n  return false unless user\n  raise Gone if deleted?\n  log if verbose\n  render\nend\n"

      expect(mutated(source, 'remove guard')).to eq(
        '#show: remove guard: `return false unless user`' => source.sub('return false unless user', 'nil'),
        '#show: remove guard: `raise Gone if deleted?`' => source.sub('raise Gone if deleted?', 'nil')
      )
    end

    it 'does not treat an if with an else as a guard' do
      expect(mutated("if a\n  return 1\nelse\n  2\nend", 'remove guard')).to be_empty
    end

    it 'changes integer constants by one in both directions' do
      expect(mutated('LIMIT = 10', 'change number')).to eq(
        'LIMIT: change number: 10 -> 11' => 'LIMIT = 11', 'LIMIT: change number: 10 -> 9' => 'LIMIT = 9'
      )
    end

    it 'flips boolean literals' do
      expect(mutated('ENABLED = false', 'flip boolean').values).to eq(['ENABLED = true'])
    end

    it 'swaps and/or and tries each operand alone' do
      source = 'owner?(user) || shared?(user)'

      expect(mutated(source, 'swap and/or').values).to eq(['owner?(user) && shared?(user)'])
      expect(mutated(source, 'keep left operand').values).to eq(['owner?(user)'])
      expect(mutated(source, 'keep right operand').values).to eq(['shared?(user)'])
    end

    it 'drops the last call of a chain, but not a call on a constant' do
      expect(mutated('spots.public_spots.near(2)', 'drop call').values).to eq(%w[spots.public_spots spots.near(2)])
      expect(mutated('Spot.where(a: 1)', 'drop call')).to be_empty
    end

    it 'does not drop calls whose removal cannot change behaviour' do
      expect(mutated('user.id', 'drop call')).to be_empty
      expect(mutated('"x".freeze', 'drop call')).to be_empty
      %w[scope.includes(:likes) user_spots.loaded? current_user.present? lat.to_f].each do |source|
        expect(mutated(source, 'drop call')).to be_empty, source
      end
      expect(mutated('scope.not_smoke_owned', 'drop call')).not_to be_empty
    end

    it 'names the enclosing method, class method, scope or constant in the id' do
      source = <<~RUBY
        class Spot
          LIMIT = 3
          scope :near, -> { where(a: 1).order(:b) }
          def self.sorted(dir) = dir == 'oldest'
          def owned? = users.any?
          validates :name, presence: true
        end
      RUBY

      expect(mutants(source).map { |mutant| mutant.id.split(': ').first }.uniq)
        .to eq(['LIMIT', 'scope :near', '.sorted', '#owned?', '(class body)'])
    end

    it 'keeps ids free of line numbers, so unrelated edits do not change them' do
      source = "def a\n  x > 1\nend\n"

      expect(mutants("# a new comment\n\n#{source}").map(&:id)).to eq(mutants(source).map(&:id))
      expect(mutants("# a new comment\n\n#{source}").map(&:line)).not_to eq(mutants(source).map(&:line))
    end

    it 'numbers identical changes within one method' do
      ids = mutants("def a\n  x.b\n  x.b\nend\n").map(&:id)

      expect(ids).to eq(['#a: drop call: `x.b`: drop `.b`', '#a: drop call: `x.b`: drop `.b` (#2)'])
    end

    it 'only proposes mutants that still parse' do
      source = File.read(File.expand_path('../../app/controllers/ai_controller.rb', __dir__))

      mutants(source).each { |mutant| expect(Prism.parse(mutant.apply(source))).to be_success, mutant.id }
    end

    it 'handles multibyte source before the mutated code' do
      source = "# ~0.01° ≈ 0.7 mi\nLIMIT = 2\n"

      expect(mutated(source, 'change number').values).to include("# ~0.01° ≈ 0.7 mi\nLIMIT = 3\n")
    end

    it 'rejects source that does not parse' do
      expect { mutants('def (') }.to raise_error(ArgumentError, /cannot parse/)
    end
  end

  describe described_class::Config do
    let(:data) do
      { 'subjects' => [{ 'name' => 'Trips', 'file' => 'app/models/trip.rb', 'specs' => ['spec/models/trip_spec.rb'],
                         'only' => ['#deletable_by?'],
                         'equivalent' => [{ 'mutant' => '#deletable_by?: x', 'reason' => 'same query' }] }] }
    end

    it 'reads subjects with their specs, filter and equivalent list' do
      subject = described_class.parse(data).first

      expect(subject.to_h).to include(name: 'Trips', file: 'app/models/trip.rb', specs: ['spec/models/trip_spec.rb'],
                                      only: ['#deletable_by?'], equivalent: { '#deletable_by?: x' => 'same query' })
    end

    it 'refuses an equivalent mutant without a reason' do
      data['subjects'].first['equivalent'].first['reason'] = ' '

      expect { described_class.parse(data) }.to raise_error(ArgumentError, /needs a reason/)
    end

    it 'limits a subject to the scopes named in `only`' do
      subject = described_class.parse(data).first
      source = "LIMIT = 1\ndef deletable_by?(user) = user == creator\ndef other = a == b\n"

      expect(subject.mutants(source).map(&:id)).to eq(['#deletable_by?: flip comparison: `user == creator`: == -> !='])
    end

    it 'parses the real config, and every subject and spec file in it exists' do
      root = File.expand_path('../..', __dir__)
      subjects = described_class.load(File.join(root, 'config/mutation.yml'))

      expect(subjects).not_to be_empty
      subjects.each do |subject|
        expect([subject.file, *subject.specs].reject { |path| File.file?(File.join(root, path)) }).to be_empty
        expect(subject.mutants(File.read(File.join(root, subject.file)))).not_to be_empty, subject.file
      end
    end

    it 'runs the workflow on a pull request that touches any subject' do
      root = File.expand_path('../..', __dir__)
      workflow = File.read(File.join(root, '.github/workflows/mutation.yml'))

      missing = described_class.load(File.join(root, 'config/mutation.yml')).map(&:file).reject do |file|
        workflow.include?(%(- "#{file}"\n))
      end
      expect(missing).to be_empty
    end

    it 'lists no equivalent mutant in the real config that the mutator does not produce' do
      root = File.expand_path('../..', __dir__)

      described_class.load(File.join(root, 'config/mutation.yml')).each do |subject|
        ids = subject.mutants(File.read(File.join(root, subject.file))).map(&:id)
        expect(subject.equivalent.keys - ids).to be_empty, subject.file
      end
    end
  end

  describe described_class::Runner do
    def part(index, of, queue)
      described_class.new(subjects: [], shard: [index, of]).send(:in_shard, queue)
    end

    it 'puts every mutant in exactly one part, spreading neighbours across them' do
      queue = (1..10).to_a
      parts = (1..3).map { |index| part(index, 3, queue) }

      expect(parts).to eq([[1, 4, 7, 10], [2, 5, 8], [3, 6, 9]])
      expect(parts.flatten.sort).to eq(queue)
    end

    it 'runs everything when not split' do
      expect(described_class.new(subjects: []).send(:in_shard, [1, 2])).to eq([1, 2])
    end
  end

  # What the weekly mutation-tester agent starts from (mutation-week skill).
  # /admin reads the posts through script/agent_loop/voice.rb. Without them the
  # admin specs fail in the copy before any mutant is made.
  describe described_class::Worker do
    def write(root, path)
      FileUtils.mkdir_p(File.dirname(File.join(root, path)))
      File.write(File.join(root, path), path)
    end

    # The given paths that end up in a worker's copy of a repository of them.
    def copied(paths)
      Dir.mktmpdir do |root|
        system('git', 'init', '-q', root, exception: true)
        [*paths, 'app/assets/builds/.keep'].each { |path| write(root, path) }
        described_class.new(AgentLoop::Mutation::Runner.new(subjects: [], root:), 0).send(:copy)
        paths.select { |path| File.file?(File.join(root, 'tmp/mutation/sandbox-0', path)) }
      end
    end

    it 'copies work/announcements/, which /admin reads, and nothing else from work/' do
      needed = ['app/models/spot.rb', AgentLoop::Voice::REFERENCE, 'work/announcements/2026-12-20-post.md']
      skipped = %w[work/ideas.md work/cards/a.md work/announcements.md work/market/announcements/a.md
                   docs/ci.md e2e/a.ts ios/a.swift .claude/a.md .github/a.yml]

      expect(copied(needed + skipped)).to eq(needed)
    end
  end

  describe 'a file that is not in the config yet' do
    def cli(*argv)
      out = StringIO.new
      err = StringIO.new
      [described_class.cli(argv, out:, err:), out.string, err.string]
    end

    it 'lists the critical files nothing mutates yet, and only those' do
      status, out, = cli('--unlisted')
      configured = described_class::Config.load('config/mutation.yml').map(&:file)

      expect(status).to eq(0)
      expect(out.lines(chomp: true)).to eq(CoverageFloor::CRITICAL_FILES.keys - configured)
    end

    it 'mutates a file named with --try, without the config knowing it' do
      status, out, = cli('--try', 'app/models/follow.rb', '--spec', 'spec/models/follow_spec.rb', '--list')

      expect(status).to eq(0)
      expect(out).to include('app/models/follow.rb:')
      expect(out.lines.grep_v(%r{\Aapp/models/follow\.rb:})).to eq([])
    end

    it 'refuses --try without a spec, or for a file the config already has' do
      expect(cli('--try', 'app/models/follow.rb', '--list')).to match([2, '', /needs at least one --spec/])
      expect(cli('--try', 'app/models/trip.rb', '--spec', 'spec/models/trip_spec.rb', '--list'))
        .to match([2, '', /already in config/])
    end

    # The path is written to in each worker's copy, so `..` could reach a real file.
    it 'refuses --try for a path that is not a plain file of the repository' do
      ['../outside.rb', "#{Dir.pwd}/app/models/follow.rb", 'app/../app/models/follow.rb', './app/models/trip.rb',
       'config/master.key', 'app/models/no_such_file.rb'].each do |path|
        expect(cli('--try', path, '--spec', 'spec/models/follow_spec.rb', '--list'))
          .to match([2, '', /is not a file of this repository/]), path
      end
    end

    it 'does not pass a config without subjects' do
      Tempfile.create(['empty', '.yml']) do |file|
        file.write("subjects: []\n")
        file.close

        expect(cli('--config', file.path, '--list')).to match([2, '', /no such subject in the config/])
      end
    end
  end

  describe described_class::Report do
    let(:subject_file) { AgentLoop::Mutation::Subject.new(name: 'Trips', file: 'app/models/trip.rb', specs: ['spec/models/trip_spec.rb'], only: [], equivalent: {}) }

    def outcome(status, id = status.to_s, reason: nil)
      AgentLoop::Mutation::Outcome.new(subject: subject_file, mutant_id: id, line: 4, status:, reason:)
    end

    it 'passes when every mutant is killed, timed out or accepted as equivalent' do
      report = described_class.new([outcome(:killed), outcome(:timeout), outcome(:equivalent, reason: 'same query')])

      expect(report).not_to be_failed
      expect(report.to_markdown).to include('ok: every mutant is killed', 'Score 100.0%', 'same query', '| Trips |')
    end

    it 'fails on a survivor and names it with its file and line' do
      report = described_class.new([outcome(:killed), outcome(:survived, '#a: negate condition: `x`')])

      expect(report).to be_failed
      expect(report.to_markdown).to include('FAILED: 1 surviving', "`app/models/trip.rb:4` `#a: negate condition: 'x'`",
                                            '50.0%', 'bin/mutation-test --subject')
    end

    it 'gives the author of a failing change the command, the spec file and the exact id' do
      markdown = described_class.new([outcome(:survived, '#a: negate condition: `x`')]).to_markdown

      command = "bin/mutation-test --subject app/models/trip.rb\n#   line 4  #a: negate condition: `x`"
      expect(markdown).to include('add the examples to `spec/models/trip_spec.rb`', command)
    end

    it 'fails on a stale equivalent entry' do
      report = described_class.new([outcome(:stale, reason: 'a spec kills this mutant now')])

      expect(report).to be_failed
      expect(report.to_markdown).to include('Stale entries', 'a spec kills this mutant now')
    end

    it 'fails when the time limit left mutants unrun' do
      report = described_class.new([outcome(:killed)], unfinished: 3)

      expect(report).to be_failed
      expect(report.to_markdown).to include('stopped at the time limit with 3 mutant(s) not run')
    end

    it 'leaves equivalent mutants out of the score' do
      report = described_class.new([outcome(:killed), outcome(:equivalent, reason: 'r')])

      expect(report.score([outcome(:killed), outcome(:survived), outcome(:equivalent)])).to eq(50.0)
      expect(report.to_markdown).to include('100.0%')
    end
  end
end

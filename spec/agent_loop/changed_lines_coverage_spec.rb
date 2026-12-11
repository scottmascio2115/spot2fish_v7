# frozen_string_literal: true

require 'spec_helper'
require 'json'
require 'open3'
require 'tmpdir'
require_relative '../../script/agent_loop/changed_lines_coverage'

RSpec.describe AgentLoop::ChangedLinesCoverage do
  around do |example|
    Dir.mktmpdir('changed-lines') do |dir|
      @root = dir
      example.run
    end
  end

  attr_reader :root

  def write(path, content)
    full = File.join(root, path)
    FileUtils.mkdir_p(File.dirname(full))
    File.write(full, content)
  end

  # A `git diff -U0` that adds the given lines (numbers as in the new file).
  def diff_adding(path, lines, header: nil)
    hunks = lines.map { |line| "@@ -0,0 +#{line} @@\n+#{File.readlines(File.join(root, path))[line - 1]}" }.join
    AgentLoop::Diff.new("diff --git a/#{path} b/#{path}\n#{header}--- a/#{path}\n+++ b/#{path}\n#{hunks}")
  end

  def ruby_coverage(*runs)
    described_class::RubyCoverage.new(runs)
  end

  def ruby_check(diff, *runs)
    described_class.checks(diff:, ruby: ruby_coverage(*runs), root:).first
  end

  def js_check(diff, report)
    described_class.checks(diff:, js: described_class::JsCoverage.new(report), root:).first
  end

  let(:model) do
    <<~RUBY
      # frozen_string_literal: true

      class Tide
        def high?
          level > 3
        end

        def low?
          level < 1
        end
      end
    RUBY
  end
  let(:model_path) { 'app/models/tide.rb' }
  let(:model_lines) { [nil, nil, 1, 1, 4, nil, nil, 1, 0, nil, nil] }

  before { write(model_path, model) }

  describe 'changed Ruby lines' do
    it 'passes when every changed executable line was run' do
      check = ruby_check(diff_adding(model_path, [4, 5, 6]), "#{root}/#{model_path}" => { 'lines' => model_lines })

      expect(check).not_to be_failed
      expect([check.executable, check.covered]).to eq([2, 2])
    end

    it 'fails and names each changed line no test ran' do
      check = ruby_check(diff_adding(model_path, [8, 9, 10]), "#{root}/#{model_path}" => { 'lines' => model_lines })

      expect(check).to be_failed
      expect(check.uncovered.map { |item| [item.path, item.line, item.text] }).to eq([[model_path, 9, 'level < 1']])
    end

    it 'ignores unrun lines the change did not touch' do
      check = ruby_check(diff_adding(model_path, [5]), "#{root}/#{model_path}" => { 'lines' => model_lines })

      expect(check).not_to be_failed
    end

    it 'counts a line as run when either merged result ran it' do
      first = { "#{root}/#{model_path}" => { 'lines' => model_lines } }
      second = { "#{root}/#{model_path}" => { 'lines' => [nil, nil, 1, 1, 0, nil, nil, 1, 2, nil, nil] } }

      expect(ruby_check(diff_adding(model_path, [9]), first, second)).not_to be_failed
    end

    it 'reads results recorded at another checkout path' do
      check = ruby_check(diff_adding(model_path, [9]),
                         "/home/runner/work/app/app/#{model_path}" => { 'lines' => model_lines })

      expect(check.uncovered.map(&:line)).to eq([9])
    end

    it 'treats every executable line of a file no spec loaded as unrun' do
      check = ruby_check(diff_adding(model_path, [3, 4, 5]), {})

      expect(check.uncovered.map(&:line)).to eq([3, 4, 5])
    end

    it 'skips deleted files, files out of scope and excluded files' do
      write('db/migrate/1_add_tides.rb', "class AddTides; end\n")
      write('config/initializers/tides.rb', "TIDES = 1\n")
      text = [
        diff_adding('db/migrate/1_add_tides.rb', [1]), diff_adding('config/initializers/tides.rb', [1])
      ].flat_map(&:files)
      diff = AgentLoop::Diff.new("diff --git a/app/models/gone.rb b/app/models/gone.rb\ndeleted file mode 100644\n" \
                                 "--- a/app/models/gone.rb\n+++ /dev/null\n@@ -1 +0,0 @@\n-class Gone; end\n")
      diff.files.concat(text)

      check = ruby_check(diff, {})

      expect(check).not_to be_failed
      expect(check).not_to be_any
    end
  end

  describe 'one-line methods' do
    let(:model) { "class Tide\n  def slack? = level == 2\n\n  def high?\n    level > 3\n  end\nend\n" }
    let(:lines) { [1, 1, nil, 1, 0, nil, nil] }

    def methods(slack:, high: 0)
      { '["Tide", :slack?, 2, 2, 2, 25]' => slack, '["Tide", :high?, 4, 2, 6, 5]' => high }
    end

    it 'fails a changed one-line method no test called, although its line ran on load' do
      check = ruby_check(diff_adding(model_path, [2]),
                         "#{root}/#{model_path}" => { 'lines' => lines, 'methods' => methods(slack: 0) })

      expect(check).to be_failed
      expect(check.uncovered).to be_empty
      expect(check.uncalled.map do |item|
        [item.line, item.name, item.text]
      end).to eq([[2, 'slack?', 'def slack? = level == 2']])
    end

    it 'passes once either merged result called it' do
      runs = [0, 3].map do |calls|
        { "#{root}/#{model_path}" => { 'lines' => lines, 'methods' => methods(slack: calls) } }
      end

      expect(ruby_check(diff_adding(model_path, [2]), *runs)).not_to be_failed
    end

    it 'ignores uncalled methods the change did not touch' do
      check = ruby_check(diff_adding(model_path, [4]),
                         "#{root}/#{model_path}" => { 'lines' => lines, 'methods' => methods(slack: 0, high: 1) })

      expect(check).not_to be_failed
    end

    it 'reports a longer uncalled method once, by its unrun lines' do
      check = ruby_check(diff_adding(model_path, [4, 5]),
                         "#{root}/#{model_path}" => { 'lines' => lines, 'methods' => methods(slack: 1) })

      expect(check.uncovered.map(&:line)).to eq([5])
      expect(check.uncalled).to be_empty
    end

    it 'lets a method skip with a reason through and names the method in the report' do
      write(model_path, model.sub('level == 2', 'level == 2 # simplecov:disable method only called from the console'))
      data = { "#{root}/#{model_path}" => { 'lines' => lines, 'methods' => methods(slack: 0) } }

      expect(ruby_check(diff_adding(model_path, [2]), data).uncalled).to be_empty
      write(model_path, model)
      report = described_class::Report.new([ruby_check(diff_adding(model_path, [2]), data)],
                                           base: 'origin/main').to_markdown
      expect(report).to include('Changed methods no test calls', '`app/models/tide.rb:2`')
    end
  end

  describe 'renamed and moved files' do
    it 'ignores a file that only moved' do
      diff = AgentLoop::Diff.new("diff --git a/app/models/wave.rb b/#{model_path}\nsimilarity index 100%\n" \
                                 "rename from app/models/wave.rb\nrename to #{model_path}\n")

      expect(ruby_check(diff, {})).not_to be_any
    end

    it 'checks only the edited lines of a file that moved and changed' do
      header = "similarity index 90%\nrename from app/models/wave.rb\nrename to #{model_path}\n"
      diff = diff_adding(model_path, [9], header:)

      check = ruby_check(diff, "#{root}/#{model_path}" => { 'lines' => model_lines })

      expect(check.uncovered.map(&:line)).to eq([9])
      expect(check.executable).to eq(1)
    end
  end

  describe 'branches of changed conditionals' do
    let(:model) do
      <<~RUBY
        class Tide
          def label
            high? ? 'high' : 'low'
          end

          def owner_name
            owner&.name
          end
        end
      RUBY
    end
    let(:model_lines) { [1, 1, 2, nil, nil, 1, 2, nil, nil] }
    let(:branches) do
      {
        '[:if, 0, 3, 4, 3, 26]' => { '[:then, 1, 3, 12, 3, 18]' => 2, '[:else, 2, 3, 21, 3, 26]' => 0 },
        '[:"&.", 3, 7, 4, 7, 15]' => { '[:then, 4, 7, 4, 7, 15]' => 2, '[:else, 5, 7, 4, 7, 15]' => 0 }
      }
    end
    let(:run) { { "#{root}/#{model_path}" => { 'lines' => model_lines, 'branches' => branches } } }

    it 'fails when an arm of a changed conditional is never taken, although the line ran' do
      check = ruby_check(diff_adding(model_path, [3]), run)

      expect(check.uncovered).to be_empty
      expect(check).to be_failed
      expect(check.untaken.map { |item| [item.line, item.arm] }).to eq([[3, 'if: `else` (line 3) never taken']])
      expect([check.arms, check.arms_taken]).to eq([2, 1])
    end

    it 'reads safe-navigation branches' do
      check = ruby_check(diff_adding(model_path, [7]), run)

      expect(check.untaken.map(&:arm)).to eq(['&.: `else` (line 7) never taken'])
    end

    it 'ignores conditionals the change did not touch' do
      expect(ruby_check(diff_adding(model_path, [2]), run)).not_to be_failed
    end

    it 'adds up an arm across merged results' do
      other = { "#{root}/#{model_path}" => { 'lines' => model_lines, 'branches' => {
        '[:if, 0, 3, 4, 3, 26]' => { '[:then, 1, 3, 12, 3, 18]' => 0, '[:else, 2, 3, 21, 3, 26]' => 1 }
      } } }

      expect(ruby_check(diff_adding(model_path, [3]), run, other)).not_to be_failed
    end
  end

  describe 'coverage skips' do
    let(:model_lines) { [nil, nil, 1, nil, 1, 0, nil, nil, nil] }

    def model_with(open, close = '# :nocov:')
      <<~RUBY
        # frozen_string_literal: true

        class Tide
          #{open}
          def jruby_only
            raise 'unreachable'
          end
          #{close}
        end
      RUBY
    end

    def check_for(source, lines)
      write(model_path, source)
      ruby_check(diff_adding(model_path, lines), "#{root}/#{model_path}" => { 'lines' => model_lines })
    end

    it 'lets a skipped block through when it states its reason, and lists it' do
      check = check_for(model_with('# :nocov: only reachable on JRuby'), [4, 5, 6, 7, 8])

      expect(check).not_to be_failed
      expect(check.skips.map { |skip| [skip.line, skip.reason, skip.changed_lines, skip.added] })
        .to eq([[4, 'only reachable on JRuby', 5, true]])
    end

    it 'fails a skip the change adds without a reason' do
      check = check_for(model_with('# :nocov:'), [4, 5, 6, 7, 8])

      expect(check).to be_failed
      expect(check.uncovered).to be_empty
    end

    it 'understands simplecov:disable blocks and their reason' do
      check = check_for(model_with('# simplecov:disable — only reachable on JRuby', '# simplecov:enable'), [4, 5, 6])

      expect(check).not_to be_failed
      expect(check.skips.first.reason).to eq('only reachable on JRuby')
    end

    it 'understands an inline simplecov:disable, which covers its own line only' do
      write(model_path, "class Tide\n  def a = boom # simplecov:disable line never runs here\n  def b = boom\nend\n")
      diff = diff_adding(model_path, [2, 3])
      check = ruby_check(diff, "#{root}/#{model_path}" => { 'lines' => [1, 0, 0, nil] })

      expect(check.uncovered.map(&:line)).to eq([3])
      expect(check.skips.map { |skip| [skip.line, skip.reason] }).to eq([[2, 'never runs here']])
    end

    it 'lists lines added inside a skip that was already there, without failing' do
      check = check_for(model_with('# :nocov:'), [6])

      expect(check).not_to be_failed
      expect(check.skips.map { |skip| [skip.line, skip.added] }).to eq([[4, false]])
    end

    it 'ignores skip markers inside strings' do
      write(model_path, "class Tide\n  NOTE = <<~TEXT\n    # :nocov:\n  TEXT\n  def a = boom\nend\n")
      check = ruby_check(diff_adding(model_path, [5]),
                         "#{root}/#{model_path}" => { 'lines' => [1, 1, nil, nil, 0, nil] })

      expect(check.uncovered.map(&:line)).to eq([5])
    end
  end

  describe 'changed JavaScript lines' do
    let(:js_path) { 'app/javascript/controllers/tide_controller.js' }
    let(:js) do
      <<~JS
        export function label(level) {
          const high = level > 3
          if (high) {
            return "high"
          }
          return "low"
        }
      JS
    end
    let(:report) do
      { "/somewhere/else/#{js_path}" => {
        'statementMap' => {
          '0' => { 'start' => { 'line' => 2 } }, '1' => { 'start' => { 'line' => 3 } },
          '2' => { 'start' => { 'line' => 4 } }, '3' => { 'start' => { 'line' => 6 } }
        },
        's' => { '0' => 2, '1' => 2, '2' => 0, '3' => 2 },
        'branchMap' => { '0' => { 'type' => 'if', 'line' => 3,
                                  'locations' => [{ 'start' => { 'line' => 3 } }, { 'start' => {} }] } },
        'b' => { '0' => [0, 2] }
      } }
    end

    before { write(js_path, js) }

    it 'fails on a changed statement no test ran and on an untaken arm' do
      check = js_check(diff_adding(js_path, [2, 3, 4]), report)

      expect(check.uncovered.map(&:line)).to eq([4])
      expect(check.untaken.map(&:arm)).to eq(['if: `arm 1` (line 3) never taken'])
    end

    it 'passes when the changed statements ran' do
      expect(js_check(diff_adding(js_path, [2, 6]), report)).not_to be_failed
    end

    it 'fails a changed file the report does not measure' do
      write('app/javascript/controllers/new_controller.js', "export const a = 1\n")

      check = js_check(diff_adding('app/javascript/controllers/new_controller.js', [1]), report)

      expect(check).to be_failed
      expect(check.unmeasured).to eq(['app/javascript/controllers/new_controller.js'])
    end

    it 'lists an ignore hint with its reason and fails one without' do
      write(js_path,
            "/* v8 ignore next -- jsdom has no layout */\nexport const a = 1\n// v8 ignore next\nexport const b = 2\n")
      check = js_check(diff_adding(js_path, [1, 2, 3, 4]),
                       js_path => { 'statementMap' => {}, 's' => {}, 'branchMap' => {}, 'b' => {} })

      expect(check.skips.map { |skip| [skip.line, skip.reason] }).to eq([[1, 'jsdom has no layout'], [3, '']])
      expect(check).to be_failed
    end
  end

  describe 'the report' do
    it 'names each uncovered line and says how to reproduce' do
      checks = described_class.checks(diff: diff_adding(model_path, [9]), root:,
                                      ruby: ruby_coverage("#{root}/#{model_path}" => { 'lines' => model_lines }))
      report = described_class::Report.new(checks, base: 'HEAD^1')

      expect(report).to be_failed
      expect(report.to_markdown).to include('`app/models/tide.rb:9`', '`level < 1`', 'FAILED',
                                            'bin/changed-lines-coverage --only ruby --base origin/main')
    end

    it 'has no fix section when everything is covered' do
      checks = described_class.checks(diff: diff_adding(model_path, [5]), root:,
                                      ruby: ruby_coverage("#{root}/#{model_path}" => { 'lines' => model_lines }))

      expect(described_class::Report.new(checks, base: 'origin/main').to_markdown).not_to include('How to fix')
    end
  end

  describe '.cli against a real repository' do
    def git(*args)
      _out, err, status = Open3.capture3('git', '-C', root, '-c', 'user.name=spec',
                                         '-c', 'user.email=spec@example.test',
                                         '-c', 'commit.gpgsign=false', *args)
      raise err unless status.success?
    end

    def run_cli(*args)
      out = StringIO.new
      err = StringIO.new
      status = described_class.cli(['--root', root, '--base', 'base', '--only', 'ruby', *args], out:, err:)
      [status, out.string, err.string]
    end

    before do
      git('init', '-q', '-b', 'main')
      git('add', '.')
      git('commit', '-q', '-m', 'base')
      git('branch', 'base')
      write(model_path, model.sub("  def low?\n", "  def slack?\n    level == 2\n  end\n\n  def low?\n"))
      git('commit', '-q', '-am', 'add an untested method')
      lines = [nil, nil, 1, 1, 4, nil, nil, 1, 0, nil, nil, 1, 1, nil, nil]
      write('coverage/.resultset.json',
            JSON.dump('RSpec' => { 'coverage' => { "#{root}/#{model_path}" => { 'lines' => lines } } }))
    end

    it 'exits 1 and names the untested line a commit added' do
      status, out, = run_cli

      expect(status).to eq(1)
      expect(out).to include('`app/models/tide.rb:9`', '`level == 2`')
    end

    it 'exits 0 once a result covers the line' do
      write('second.json',
            JSON.dump('RSpec' => { 'coverage' => { "#{root}/#{model_path}" => { 'lines' => ([nil] * 8) + [1] } } }))
      status, = run_cli('--resultset', "#{root}/coverage/.resultset.json", '--resultset', "#{root}/second.json")

      expect(status).to eq(0)
    end

    it 'exits 2 when the coverage result is missing' do
      status, _out, err = run_cli('--resultset', "#{root}/nope.json")

      expect(status).to eq(2)
      expect(err).to include('changed-lines-coverage:')
    end
  end
end

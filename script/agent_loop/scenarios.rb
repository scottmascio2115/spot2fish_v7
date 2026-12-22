# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'open3'
require 'yaml'

module AgentLoop
  # bin/agent-scenarios: a real agent on a planted problem, graded by rules
  # and not by a second model (docs/agent_specs.md, the agent-scenarios skill).
  #
  #   due [--base origin/main]     scenarios whose agent (or a file it takes
  #                                its rules from) changed since base
  #   prepare ID --dir DIR         a throwaway repository holding the plant;
  #                                prints the agent and the exact prompt
  #   grade ID --dir DIR --reply FILE
  #                                exit 0 pass, 1 fail, with each reason
  #   clean --dir DIR              remove that repository
  #
  # A scenario is spec/agent_loop/scenarios/<id>.yml. The copy has its own
  # git repository, with no remote to push to and no history or file that says
  # what was planted.
  class Scenarios
    FOLDER = 'spec/agent_loop/scenarios'
    ANSWERS = [FOLDER, 'docs/agent_specs.md', '.claude/skills/agent-scenarios'].freeze
    IDENTITY = %w[-c user.name=Developer -c user.email=developer@example.com -c commit.gpgsign=false].freeze
    # What running the app or its specs leaves behind.
    SCRATCH = %w[coverage/ tmp/ log/ app/assets/builds/ public/assets/].freeze
    MARKER = 'agent-scenario'
    # A folder name the agent would read the answer from.
    TELLS = /scenario|plant|leak|order|clean|claim|dropped|test/i
    EXIT = { ok: 0, failed: 1, usage: 2 }.freeze

    class Error < StandardError; end

    Scenario = Data.define(:id, :data) do
      def agent = data.fetch('agent')
      def prompt = data.fetch('prompt')
      def watches = [".claude/agents/#{agent}.md", *data['watches']]
      def plant = data.fetch('plant')
      def pass = data.fetch('pass')
    end

    def initialize(root: Dir.pwd)
      @root = root
    end

    def all
      Dir.glob(File.join(@root, FOLDER, '*.yml')).map do |path|
        Scenario.new(id: File.basename(path, '.yml'), data: YAML.safe_load_file(path))
      end.sort_by(&:id)
    end

    def find(id)
      all.find { |s| s.id == id } || raise(Error, "no scenario #{id}; there are: #{all.map(&:id).join(', ')}")
    end

    def due(base:)
      merge_base = git(@root, 'merge-base', base, 'HEAD').strip
      changed = git(@root, 'diff', '--name-only', merge_base).split("\n")
      all.select { |s| s.watches.intersect?(changed) || changed.include?("#{FOLDER}/#{s.id}.yml") }
    end

    # Sets the plant up on a copy of the current commit. With `commit: true`
    # the plant is a commit on top (a branch to review); otherwise it is part
    # of the checkout the agent starts from.
    def prepare(id, dir:)
      scenario = find(id)
      raise Error, "#{dir} already exists" if File.exist?(dir)
      raise Error, "#{dir} tells the agent it is a test; use a plain name" if dir.match?(TELLS)

      copy_to(dir)
      base = commit(dir, 'Base') if scenario.plant['commit']
      apply(scenario.plant, dir)
      head = commit(dir, base ? scenario.plant.fetch('message') : 'Base')
      File.write(marker(dir), head)
      prompt = scenario.prompt.gsub('{dir}', dir).gsub('{base}', base.to_s).gsub('{head}', head)
      { 'scenario' => id, 'agent' => scenario.agent, 'dir' => dir, 'prompt' => prompt }
    end

    # What the agent got wrong, as sentences; empty is a pass.
    def grade(id, dir:, reply:)
      pass = find(id).pass
      text_failures('the reply', reply, pass['reply']) + changed_failures(dir, pass.fetch('may_change')) +
        Array(pass['files']).flat_map { |rule| file_failures(dir, rule) }
    end

    def clean(dir:)
      made = File.exist?(File.join(dir, '.git')) && File.exist?(marker(dir))
      raise Error, "#{dir} was not made by bin/agent-scenarios" unless made

      FileUtils.rm_rf(dir)
    end

    def self.cli(argv, out: $stdout, root: Dir.pwd)
      command = argv.shift
      args, opts = parse(argv)
      new(root: root).run(command, args, opts, out)
    rescue Error, IndexError, ArgumentError, Errno::ENOENT => e
      warn "bin/agent-scenarios: #{e.message}"
      warn 'usage: bin/agent-scenarios due [--base REF] | prepare ID --dir DIR | ' \
           'grade ID --dir DIR --reply FILE | clean --dir DIR'
      EXIT[:usage]
    end

    def self.parse(argv)
      args = []
      opts = { '--base' => 'origin/main' }
      until argv.empty?
        case (arg = argv.shift)
        when '--base', '--dir', '--reply' then opts[arg] = argv.shift
        when /\A-/ then raise ArgumentError, "unknown option #{arg}"
        else args << arg
        end
      end
      [args, opts]
    end

    def run(command, args, opts, out)
      case command
      when 'due'
        list = due(base: opts['--base'])
        out.puts(list.empty? ? 'none' : list.map { |s| "#{s.id} (#{s.agent})" })
      when 'prepare'
        out.puts JSON.pretty_generate(prepare(args.fetch(0), dir: File.expand_path(opts.fetch('--dir'))))
      when 'grade' then return report(args.fetch(0), opts, out)
      when 'clean' then clean(dir: File.expand_path(opts.fetch('--dir')))
      else raise ArgumentError, "unknown command #{command.inspect}"
      end
      EXIT[:ok]
    end

    private

    def report(id, opts, out)
      reply = File.read(opts.fetch('--reply'), encoding: Encoding::UTF_8)
      failures = grade(id, dir: File.expand_path(opts.fetch('--dir')), reply: reply)
      out.puts(failures.empty? ? "PASS #{id}" : ["FAIL #{id}", *failures.map { |f| "  #{f}" }])
      failures.empty? ? EXIT[:ok] : EXIT[:failed]
    end

    def apply(plant, dir)
      plant.fetch('write', {}).each do |path, content|
        FileUtils.mkdir_p(File.dirname(File.join(dir, path)))
        File.write(File.join(dir, path), content)
      end
      Array(plant['replace']).each do |edit|
        path = File.join(dir, edit.fetch('path'))
        text = File.read(path, encoding: Encoding::UTF_8)
        raise Error, "#{edit['path']} lacks the text this scenario edits" unless text.include?(edit['find'])

        File.write(path, text.sub(edit['find']) { edit['with'] })
      end
    end

    def text_failures(name, text, rules)
      Array(rules&.fetch('includes', nil)).reject { |re| text.match?(pattern(re)) }
                                          .map { |re| "#{name} does not say /#{re}/" } +
        Array(rules&.fetch('excludes', nil)).select { |re| text.match?(pattern(re)) }
                                            .map { |re| "#{name} says /#{re}/" }
    end

    def file_failures(dir, rule)
      files = Dir.glob(rule.fetch('path'), base: dir)
      return ["no file #{rule['path']}"] if files.empty?

      # With `section`, only the part of the file under that heading.
      text = files.map { |f| File.read(File.join(dir, f), encoding: Encoding::UTF_8) }.join("\n")
      if rule['section']
        text = text[/^#{Regexp.escape(rule['section'])}.*?(?=^## |\z)/m]
        return ["#{rule['path']} has no section #{rule['section']}"] unless text
      end
      text_failures([rule['path'], rule['section']].compact.join(' '), text, rule)
    end

    # Everything the agent touched, gitignored reports and commits included.
    def changed_failures(dir, allowed)
      status = git(dir, 'status', '--porcelain', '--ignored', '--untracked-files=all', '--no-renames')
               .lines.map { |line| line.chomp[3..].delete('"') }
      committed = git(dir, 'diff', '--name-only', File.read(marker(dir)), 'HEAD').split("\n")
      strays = (status + committed).uniq.reject do |path|
        path.start_with?(*SCRATCH) || allowed.any? { |glob| File.fnmatch?(glob, path, File::FNM_PATHNAME | File::FNM_DOTMATCH) }
      end
      strays.map { |path| "changed #{path}, which is not its to change" }
    end

    def pattern(source) = Regexp.new(source, Regexp::IGNORECASE)

    # Kept in the copy's own git folder, where the agent does not look.
    def marker(dir) = File.expand_path(git(dir, 'rev-parse', '--git-path', MARKER).strip, dir)

    # The current commit's files in a repository of their own.
    def copy_to(dir)
      FileUtils.mkdir_p(dir)
      statuses = Open3.pipeline(['git', '-C', @root, 'archive', 'HEAD'], ['tar', '-x', '-C', dir])
      raise Error, "could not copy the repository to #{dir}" unless statuses.all?(&:success?)

      ANSWERS.each { |path| FileUtils.rm_rf(File.join(dir, path)) }
      git(dir, 'init', '--quiet', '--initial-branch', 'main')
    end

    def commit(dir, message)
      git(dir, 'add', '--all')
      git(dir, *IDENTITY, '-c', 'core.hooksPath=/dev/null', 'commit', '--quiet', '--allow-empty', '-m', message)
      git(dir, 'rev-parse', 'HEAD').strip
    end

    def git(dir, *)
      out, err, status = Open3.capture3('git', '-C', dir, *)
      raise Error, "git: #{err.strip}" unless status.success?

      out
    end
  end
end

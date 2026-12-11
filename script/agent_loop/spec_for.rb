# frozen_string_literal: true

require_relative 'app_map'

module AgentLoop
  # Picks the tests for a set of changed files using the app map's test map, so
  # an agent can run the specs that matter in a minute or two instead of the
  # full ~11 minute bin/verify on every iteration.
  class SpecFor
    # Changes under these paths can break anything: the plan says so and the
    # caller should run the full gate (bin/verify) before hand-off.
    GLOBAL = %w[
      Gemfile Gemfile.lock package.json yarn.lock
      config/** db/schema.rb db/migrate/** spec/rails_helper.rb spec/spec_helper.rb
      spec/support/** spec/factories/** spec/javascript/setup.js spec/javascript/test_helper.js
      app/assets/** app/views/layouts/** app/controllers/application_controller.rb
      app/models/application_record.rb
    ].freeze

    Plan = Struct.new(:rspec, :vitest, :playwright, :global, :unmapped, keyword_init: true)

    def initialize(map: AppMap.new)
      @map = map
    end

    def plan(changed, system: true)
      changed = changed.uniq
      specs = @map.specs_for(changed)
      specs = specs.reject { |p| p.start_with?('spec/system/') } unless system
      Plan.new(
        rspec: specs.select { |p| p.end_with?('_spec.rb') },
        vitest: specs.select { |p| p.end_with?('.test.js') },
        playwright: specs.select { |p| p.end_with?('.spec.ts') },
        global: changed.select { |p| GLOBAL.any? { |g| fnmatch?(g, p) } },
        unmapped: changed.select { |p| owned_code?(p) && @map.features_for([p]).empty? }
      )
    end

    # Files changed on this branch vs origin/main, plus uncommitted and untracked ones.
    def self.changed_files(base: 'origin/main')
      merge_base = git('merge-base', base, 'HEAD').strip
      committed = merge_base.empty? ? [] : git('diff', '--name-only', merge_base).split
      working = git('diff', '--name-only', 'HEAD').split
      untracked = git('ls-files', '--others', '--exclude-standard').split
      (committed + working + untracked).uniq.select { |p| File.exist?(p) }
    end

    def self.git(*args)
      IO.popen(['git', *args], err: File::NULL, &:read)
    end

    def self.cli(argv, out: $stdout)
      list_only = argv.delete('--list')
      system = !argv.delete('--no-system')
      changed = argv.empty? ? changed_files : argv
      plan = new.plan(changed, system: system)
      print_plan(plan, changed, out)
      return 0 if list_only

      run(plan, out)
    end

    def self.print_plan(plan, changed, out)
      out.puts "Changed files: #{changed.size}. RSpec: #{plan.rspec.size}, Vitest: #{plan.vitest.size}, " \
               "Playwright: #{plan.playwright.size}"
      (plan.rspec + plan.vitest + plan.playwright).each { |p| out.puts "  #{p}" }
      if plan.global.any?
        out.puts "Global changes (#{plan.global.join(', ')}): run the full bin/verify before hand-off."
      end
      return if plan.unmapped.empty?

      out.puts "Not in docs/app_map.yml yet (bin/app-map --check will fail): #{plan.unmapped.join(', ')}"
    end

    def self.run(plan, out)
      ok = true
      ok &&= system('bin/rspec', *plan.rspec) if plan.rspec.any?
      ok &&= system('yarn', '--silent', 'vitest', 'run', *plan.vitest) if plan.vitest.any?
      out.puts 'Playwright specs are not run here (they need a running server): yarn test:e2e' if plan.playwright.any?
      out.puts 'No mapped tests for these changes.' if (plan.rspec + plan.vitest).empty?
      ok ? 0 : 1
    end

    private

    def owned_code?(path)
      AppMap::WATCHED.any? { |g| fnmatch?(g, path) }
    end

    def fnmatch?(glob, path)
      pattern = glob.end_with?('/**') ? "#{glob}/*" : glob
      File.fnmatch?(pattern, path, File::FNM_PATHNAME | File::FNM_EXTGLOB)
    end
  end
end

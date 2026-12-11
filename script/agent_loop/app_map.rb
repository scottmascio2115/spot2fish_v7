# frozen_string_literal: true

require 'yaml'

module AgentLoop
  # Reads docs/app_map.yml (the feature catalog + test map) and answers two
  # questions without booting Rails:
  #
  #   check     is every watched file claimed by a feature, and does every glob
  #             in the map still match something? (drift gate for bin/verify)
  #   for(paths) which features own these files, and which specs cover them?
  #             (used by bin/spec-for to pick the tests for a change)
  class AppMap
    MAP_PATH = 'docs/app_map.yml'

    # Files that must belong to a feature. Anything new under these paths
    # without a catalog entry fails the check.
    WATCHED = %w[
      app/controllers/**/*.rb
      app/models/**/*.rb
      app/jobs/**/*.rb
      app/services/**/*.rb
      app/mailers/**/*.rb
      app/helpers/**/*.rb
      app/views/**/*.erb
      app/javascript/**/*.js
      lib/**/*.rb
      lib/tasks/*.rake
      script/**/*.rb
      spec/**/*_spec.rb
      spec/javascript/**/*.test.js
      e2e/**/*.spec.ts
      e2e-visual/**/*.spec.ts
    ].freeze

    Feature = Struct.new(:id, :name, :code, :specs, :skills, keyword_init: true)

    attr_reader :root, :features

    def initialize(root: Dir.pwd, map: nil)
      @root = root
      data = map || YAML.safe_load_file(File.join(root, MAP_PATH))
      @features = Array(data['features']).map do |f|
        Feature.new(id: f['id'], name: f['name'], code: Array(f['code']),
                    specs: Array(f['specs']), skills: Array(f['skills']))
      end
    end

    # => { unmapped: [paths], dead_globs: [[feature_id, glob]], duplicate_ids: [ids] }
    def check
      files = watched_files
      claimed = features.flat_map { |f| f.code + f.specs }
      unmapped = files.reject { |path| claimed.any? { |glob| match?(glob, path) } }
      dead = features.flat_map do |f|
        (f.code + f.specs).reject { |glob| expand(glob).any? }.map { |glob| [f.id, glob] }
      end
      dupes = features.map(&:id).tally.select { |_, n| n > 1 }.keys
      { unmapped: unmapped, dead_globs: dead, duplicate_ids: dupes }
    end

    def ok?(result = check)
      result.values.all?(&:empty?)
    end

    # Features whose code or specs claim any of the given paths.
    def features_for(paths)
      features.select do |f|
        paths.any? { |p| (f.code + f.specs).any? { |glob| match?(glob, p) } }
      end
    end

    # Existing spec files covering the given changed paths: every spec of each
    # owning feature, plus a changed path that is itself a spec.
    def specs_for(paths)
      direct = paths.select { |p| spec_file?(p) && File.exist?(File.join(root, p)) }
      mapped = features_for(paths).flat_map { |f| f.specs.flat_map { |g| expand(g) } }
      (direct + mapped).select { |p| spec_file?(p) }.uniq.sort
    end

    def spec_file?(path)
      path.end_with?('_spec.rb', '.test.js', '.spec.ts')
    end

    def self.cli(argv, out: $stdout, root: Dir.pwd)
      map = new(root: root)
      case argv.first
      when '--check', nil
        result = map.check
        report(result, out)
        map.ok?(result) ? 0 : 1
      when 'for'
        map.features_for(argv.drop(1)).each do |f|
          out.puts "#{f.id}: #{f.name}#{"  (skills: #{f.skills.join(', ')})" if f.skills.any?}"
        end
        0
      when 'specs'
        out.puts map.specs_for(argv.drop(1))
        0
      else
        out.puts 'usage: bin/app-map [--check | for <paths...> | specs <paths...>]'
        2
      end
    end

    def self.report(result, out)
      if result.values.all?(&:empty?)
        out.puts "app map OK: every watched file belongs to a feature (#{MAP_PATH})"
        return
      end
      if result[:unmapped].any?
        out.puts "Files not in any feature of #{MAP_PATH} (add each to its feature's code or specs):"
        result[:unmapped].each { |p| out.puts "  #{p}" }
      end
      if result[:dead_globs].any?
        out.puts 'Globs that match nothing (the file moved or was deleted; fix or remove the entry):'
        result[:dead_globs].each { |id, g| out.puts "  #{id}: #{g}" }
      end
      result[:duplicate_ids].each { |id| out.puts "Duplicate feature id: #{id}" }
    end

    private

    def watched_files
      WATCHED.flat_map { |glob| expand(glob) }.uniq.sort
    end

    def expand(glob)
      pattern = glob.end_with?('/**') ? "#{glob}/*" : glob
      Dir.glob(pattern, File::FNM_EXTGLOB, base: root).select { |p| File.file?(File.join(root, p)) }
    end

    def match?(glob, path)
      pattern = glob.end_with?('/**') ? "#{glob}/*" : glob
      File.fnmatch?(pattern, path, File::FNM_PATHNAME | File::FNM_EXTGLOB)
    end
  end
end

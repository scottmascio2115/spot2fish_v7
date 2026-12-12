# frozen_string_literal: true

# Records the commit being built in a REVISION file at the app root, read back
# at runtime by AppRevision (GET /up/revision). Runs with assets:precompile,
# which every deploy build runs. SOURCE_VERSION is set by the platform's build
# for git-push builds; when it is absent or not a commit sha nothing is written
# (and a stale file is removed), so the app reports "unknown" rather than a
# wrong commit. Needs no database and no app boot.
namespace :revision do
  desc 'Write the commit being built (SOURCE_VERSION) to REVISION'
  task :write do # rubocop:disable Rails/RakeEnvironment -- runs in the build, before the app can boot
    require_relative '../app_revision'

    path = File.expand_path("../../#{AppRevision::FILE}", __dir__)
    sha = AppRevision.normalize(ENV.fetch('SOURCE_VERSION', nil))
    if sha
      File.write(path, "#{sha}\n")
      puts "REVISION: #{sha}"
    else
      FileUtils.rm_f(path)
    end
  end
end

Rake::Task['assets:precompile'].enhance(['revision:write']) if Rake::Task.task_defined?('assets:precompile')

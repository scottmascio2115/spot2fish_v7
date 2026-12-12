# frozen_string_literal: true

# Shared SimpleCov setup. Loaded by spec/spec_helper.rb (every RSpec run) and
# by bin/coverage-collate (the CI job that merges the RSpec legs), so a single
# run and the merged result always measure the same files the same way.
#
# What is measured: every Ruby file the app ships, whether a spec loads it or
# not (a file nothing requires counts as 0%, it is not left out):
#   app/**/*.rb, lib/**/*.rb, lib/tasks/**/*.rake, config/initializers/**/*.rb
# Line AND branch coverage are both recorded, and so is how often each method
# was called (bin/changed-lines-coverage needs that to see a one-line method
# nothing calls: its line runs when the file loads).
#
# The minimum (the "floor") is NOT set here. A partial run (one spec file, or
# one CI leg) is always below the whole suite's number, so the floor lives in
# spec/coverage/floor.rb and only bin/coverage-collate applies it.
SimpleCov.profiles.define 'spot2fish' do
  enable_coverage :branch
  enable_coverage :method
  primary_coverage :line

  cover '{app,lib}/**/*.rb', 'lib/tasks/**/*.rake', 'config/initializers/**/*.rb'

  group 'Controllers', 'app/controllers'
  group 'Models', 'app/models'
  group 'Services', 'app/services'
  group 'Jobs', 'app/jobs'
  group 'Mailers', 'app/mailers'
  group 'Helpers', 'app/helpers'
  group 'Rake tasks', 'lib/tasks'
  group 'Libraries', 'lib/'
  group 'Initializers', 'config/initializers'
end

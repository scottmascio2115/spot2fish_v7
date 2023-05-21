# frozen_string_literal: true

# rails test:system:chrome

namespace :test do
  namespace :system do
    task chrome: :environment do |_task, _args|
      ENV['DRIVER'] = 'chrome'
      Rake::Task['test:system'].invoke
    end
  end
end
#
# namespace :test do
#   namespace :all do
#     sh 'bundle exec rubocop -A'
#     sh 'bin/rspec'
#     Rake::Task['test:system'].invoke
#     Rake::Task['test'].invoke
#   end
# end

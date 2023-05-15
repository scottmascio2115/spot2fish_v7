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

# frozen_string_literal: true

# rspec-rails gives every typed example group (model, request, job, system, ...)
# ActiveJob::TestHelper, which swaps in the :test queue adapter for the example:
# jobs are recorded, not run, and `have_enqueued_job` / `perform_enqueued_jobs`
# work. Specs outside the typed directories (spec/services, spec/lib) don't get
# it and would run enqueued jobs for real on the :async adapter; tag those with
# `:active_job` when they assert on enqueued jobs.
RSpec.configure do |config|
  config.include RSpec::Rails::RailsExampleGroup, :active_job
end

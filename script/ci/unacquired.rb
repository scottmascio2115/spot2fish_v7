# frozen_string_literal: true

module Ci
  # Recognises a workflow run that failed because GitHub never gave one of its
  # jobs a runner ("The job was not acquired by Runner of type hosted even
  # after multiple attempts"), which has happened to the macOS jobs. Such a
  # job is reported as cancelled with no runner and no steps, inside a run
  # that concluded `failure`: nothing of the commit was executed, so the
  # failure says nothing about it.
  module Unacquired
    MESSAGE = /was not acquired by Runner/i
    DONE = %w[success skipped].freeze

    module_function

    # run:  a workflow run object
    # jobs: the jobs of the attempt in question
    # annotations_for: optional ->(job) { annotation hashes }. When given, at
    #   least one unfinished job must carry GitHub's own "not acquired" message.
    def match?(run, jobs, annotations_for: nil)
      return false unless run['conclusion'] == 'failure'

      unfinished = jobs.reject { |job| DONE.include?(job['conclusion']) }
      return false if unfinished.empty?
      return false unless unfinished.all? { |job| never_started?(job) }
      return true unless annotations_for

      unfinished.any? { |job| annotations_for.call(job).any? { |a| a['message'].to_s.match?(MESSAGE) } }
    end

    def never_started?(job)
      (job['steps'] || []).empty? && job['runner_id'].to_i.zero? && job['runner_name'].to_s.empty?
    end
  end
end

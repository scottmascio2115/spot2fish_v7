# frozen_string_literal: true

require_relative 'workflows'

module Ci
  # House rules for .github/workflows that actionlint and zizmor do not check.
  # Run by workflow-lint.yml (`ruby script/ci/workflow_policy.rb`) and pinned
  # by spec/ci/workflow_policy_spec.rb. Each rule exists because the CI gate
  # or the "CI is the only reviewer" setup depends on it; docs/ci.md has the
  # reasons in full.
  class WorkflowPolicy
    Finding = Struct.new(:path, :rule, :message, keyword_init: true) do
      def to_s = "#{path}: [#{rule}] #{message}"
    end

    GATE_JOB_NAME = 'CI gate'
    # The gate assumes every pull_request workflow starts on the same events
    # it does; a workflow with other types would have no run to evaluate.
    PULL_REQUEST_TYPES = %w[opened ready_for_review reopened synchronize].freeze
    # workflow_run executes with a write-capable token in the default branch's
    # context. Only this file may use it, and it never runs code from a PR.
    WORKFLOW_RUN_ALLOWED = ['.github/workflows/requeue-unacquired.yml'].freeze
    PINNED_USE = %r{\A[\w.-]+/[\w./-]+@\h{40}\z}
    VERSION_COMMENT = /#\s*v?\d+(\.\d+)*\S*\s*\z/
    VERSIONED_IMAGE = /(:\d+\.\d+[\w.-]*|@sha256:\h{64})\z/

    def initialize(workflows)
      @workflows = workflows
    end

    def findings
      list = @workflows.flat_map { |w| workflow_findings(w) }
      gates = @workflows.sum { |w| w.jobs.values.count { |job| job['name'] == GATE_JOB_NAME } }
      unless gates == 1
        list << Finding.new(path: Workflow::DIR, rule: 'one-gate',
                            message: "exactly one job must be named #{GATE_JOB_NAME.inspect}, found #{gates}")
      end
      list
    end

    private

    def workflow_findings(workflow)
      @current = workflow
      list = []
      list.concat(permission_findings(workflow))
      list.concat(trigger_findings(workflow))
      workflow.jobs.each { |id, job| list.concat(job_findings(id, job)) }
      list.concat(uses_findings(workflow))
      list
    end

    def finding(rule, message) = Finding.new(path: @current.path, rule: rule, message: message)

    def permission_findings(workflow)
      permissions = workflow.data['permissions']
      if permissions.nil?
        return [finding('permissions',
                        'no top-level `permissions:` block; the token would get the repository default')]
      end
      return [finding('permissions', "top-level permissions are #{permissions.inspect}; list each scope")] if
        permissions.is_a?(String)

      writes = permissions.select { |_scope, level| level == 'write' }.keys
      return [] if writes.empty?

      [finding('permissions',
               "top-level write permission (#{writes.join(', ')}); grant writes on the one job that needs them")]
    end

    def trigger_findings(workflow)
      list = []
      list << finding('triggers', '`pull_request_target` runs pull request code with secrets and a write token') if
        workflow.trigger?('pull_request_target')
      list << finding('triggers', '`workflow_run` is only allowed in requeue-unacquired.yml') if
        workflow.trigger?('workflow_run') && !WORKFLOW_RUN_ALLOWED.include?(workflow.path)
      list.concat(pull_request_findings(workflow)) if workflow.trigger?('pull_request')
      if (workflow.trigger?('pull_request') || workflow.trigger?('push')) && !workflow.data.key?('concurrency')
        list << finding('concurrency', 'no `concurrency:` group; superseded pull request runs would keep running')
      end
      list
    end

    def pull_request_findings(workflow)
      list = []
      unless workflow.pull_request_types.sort == PULL_REQUEST_TYPES
        list << finding('pull-request-types',
                        "pull_request types must be exactly #{PULL_REQUEST_TYPES.inspect} (the CI gate starts on them)")
      end
      if workflow.source.match?(/\$\{\{\s*secrets\./)
        list << finding('secrets', 'a workflow that runs on pull_request must not reference `secrets.*`')
      end
      list
    end

    def job_findings(id, job)
      list = []
      return list if job['uses'] # a reusable workflow call has no runner of its own

      list << finding('timeout', "job `#{id}` has no `timeout-minutes`") unless job['timeout-minutes']
      runner = job['runs-on'].to_s
      list << finding('runner', "job `#{id}` runs on #{runner.inspect}; pin the image version") if
        runner.empty? || runner.include?('latest')
      images(job).each do |image|
        list << finding('image', "job `#{id}` uses image #{image.inspect}; pin a full version") unless
          image.match?(VERSIONED_IMAGE)
      end
      list
    end

    def images(job)
      services = (job['services'] || {}).values.map { |service| service['image'] }
      container = job['container']
      container = container['image'] if container.is_a?(Hash)
      (services + [container]).compact
    end

    # Line by line, because the version comment is not part of the YAML data.
    def uses_findings(workflow)
      workflow.source.each_line.with_index(1).filter_map do |line, number|
        next unless (match = line.match(/^\s*(?:-\s+)?uses:\s*(\S+)(.*)$/))

        target = match[1].delete('"\'')
        next if target.start_with?('./')

        if !target.match?(PINNED_USE)
          finding('pinned-actions', "line #{number}: `#{target}` is not pinned to a full commit SHA")
        elsif !match[2].match?(VERSION_COMMENT)
          finding('pinned-actions', "line #{number}: `#{target}` needs its version in a trailing comment (`# v1.2.3`)")
        end
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  findings = Ci::WorkflowPolicy.new(Ci::Workflow.all).findings
  if findings.empty?
    puts 'Workflow policy: OK.'
  else
    puts findings
    abort "Workflow policy: #{findings.size} finding(s). See docs/ci.md, \"Rules for workflows\"."
  end
end

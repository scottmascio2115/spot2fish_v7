# frozen_string_literal: true

# The scheduled work behind the public /agentic-flow page: agent runs that
# start on a schedule (config/agentic_flow.yml) and every GitHub Actions
# workflow with an `on.schedule` cron (.github/workflows/*.yml). Workflow
# schedules are read from the workflow files themselves, so the page shows
# the cron that actually runs.
class ScheduledRuns
  CONFIG = Rails.root.join('config/agentic_flow.yml')
  WORKFLOWS = Rails.root.join('.github/workflows')
  DISPLAY_ZONE = 'Eastern Time (US & Canada)'

  AgentRun = Data.define(:name, :cadence, :schedule, :command, :agents, :summary)
  Workflow = Data.define(:file, :name, :crons, :summary) do
    def schedule_label(now: Time.current) = crons.map { |cron| ScheduledRuns.describe_cron(cron, now:) }.join('; ')
  end

  def self.agent_runs(config = CONFIG)
    load_config(config).fetch('agent_runs', []).map do |run|
      AgentRun.new(**AgentRun.members.index_with { |member| run[member.to_s] })
    end
  end

  # Workflows the config describes come first, in its order; the rest by file name.
  def self.workflows(dir = WORKFLOWS, config = CONFIG)
    copy = load_config(config).fetch('workflows', {})
    ordered(Pathname(dir).glob('*.yml'), copy.keys).filter_map { |path| workflow(path, copy[path.basename.to_s]) }
  end

  def self.ordered(paths, first)
    paths.sort_by { |path| [first.index(path.basename.to_s) || first.size, path.basename.to_s] }
  end

  def self.workflow(path, summary)
    data = YAML.safe_load_file(path)
    crons = crons_in(data)
    return if crons.empty?

    file = path.basename.to_s
    Workflow.new(file:, name: data['name'] || file, crons:, summary:)
  end

  # Plain-English schedule for the cron shapes our workflows use, with the
  # UTC time shown in Eastern Time as of `now` (so it follows daylight
  # saving). Anything else is shown as the raw cron expression.
  def self.describe_cron(cron, now: Time.current)
    minute, hour, *date = cron.split
    every = every_minutes(minute, hour)
    return every if every
    return "cron #{cron}" unless date.all?('*') && [minute, hour].all? { |field| field.match?(/\A\d+\z/) }

    utc = now.utc.change(hour: hour.to_i, min: minute.to_i)
    "Daily, #{utc.strftime('%H:%M')} UTC (#{utc.in_time_zone(DISPLAY_ZONE).strftime('%-l:%M %p')} ET)"
  end

  def self.every_minutes(minute, hour)
    return unless hour == '*'
    return "Every #{60 / minute.split(',').size} minutes" if minute.include?(',')

    "Every #{minute.delete_prefix('*/')} minutes" if minute.start_with?('*/')
  end

  def self.crons_in(data)
    triggers = data[true] || data['on'] # YAML 1.1 reads a bare `on:` key as true
    schedule = triggers.is_a?(Hash) ? triggers['schedule'] : nil
    Array(schedule).filter_map { |entry| entry['cron'] }
  end

  def self.load_config(path)
    path = Pathname(path)
    path.file? ? YAML.safe_load_file(path) || {} : {}
  end
  private_class_method :ordered, :workflow, :every_minutes, :crons_in, :load_config
end

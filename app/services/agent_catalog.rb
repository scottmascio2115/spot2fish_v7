# frozen_string_literal: true

# Reads the AI agent definitions in .claude/agents/*.md (YAML front matter:
# name, description, tools, model) for the public /agentic-flow page, so the
# page lists the agents the repo ships, except UNLISTED: add, rename or retire an agent
# file and the page follows on the next deploy.
#
# Only the front matter is read. The prompt bodies stay in the repo; the page
# shows each agent's one-line description, split into what it does, who
# spawns it and the limits it works under.
class AgentCatalog
  DIR = Rails.root.join('.claude/agents')

  Agent = Data.define(:name, :purpose, :guardrails, :spawned_by, :tools, :model, :stage, :loop_order) do
    def title = name.tr('-', ' ').capitalize.gsub(/\b(qa|seo)\b/i, &:upcase)

    # The slash command that starts a standalone agent ("/announce"), if any. An
    # agent spawned by a skill ("the flag-rollout skill") is started by that
    # skill's command.
    def command
      spawned_by.to_s[%r{/[a-z][a-z-]*}] || spawned_by.to_s[/\bthe ([a-z][a-z-]*) skill\b/, 1]&.then { "/#{it}" }
    end

    def in_loop? = !loop_order.nil?

    # "inherit" runs on the orchestrator's model; anything else is named.
    def model_label = model == 'inherit' ? 'Orchestrator model' : model.to_s.capitalize
  end

  # Where each feature-loop agent sits in the pipeline, in pipeline order. An
  # agent file not listed here is shown as a standalone (slash-command) agent.
  LOOP_STAGES = {
    'brainstormer' => 'Ideas',
    'market-scout' => 'Ideas · weekly',
    'maintainer' => 'Ideas',
    'triager' => 'Ideas · Sentry intake',
    'product-judge' => 'Gates 0 and 1',
    'refiner' => 'Cards',
    'developer' => 'Build',
    'merge-conflict-resolver' => 'Build',
    'reviewer' => 'Review',
    'qa' => 'QA',
    'risk-scorer' => 'Gate 2',
    'migration-guard' => 'Gate 2',
    'visual-reviewer' => 'Gate 2',
    'privacy-auditor' => 'Gate 2',
    'releaser' => 'Release',
    'release-watcher' => 'Post-deploy'
  }.freeze

  # Left off the page: the agents behind Scott's blog and LinkedIn posts. The
  # posts don't say who or what works on them, so the page doesn't either.
  UNLISTED = %w[announcer blog-critic blog-ideator blog-judge blog-ux-reviewer].freeze

  GUARDRAIL = /\b(never|read-only|suggests only)\b/i

  def self.all(dir = DIR)
    new(dir).agents
  end

  def initialize(dir)
    @dir = Pathname(dir)
  end

  def agents
    @agents ||= files.filter_map { |path| build(path) }.sort_by { |agent| sort_key(agent) }
  end

  private

  def files
    return [] unless @dir.directory?

    @dir.glob('*.md')
  end

  def build(path)
    meta = front_matter(path.read)
    name = meta['name'].to_s
    return if name.empty? || meta['description'].blank? || UNLISTED.include?(name)

    Agent.new(name:, **description_parts(meta['description'].to_s), **runtime(meta),
              stage: LOOP_STAGES[name], loop_order: LOOP_STAGES.keys.index(name))
  end

  def runtime(meta)
    { tools: meta['tools'].to_s.split(/,\s*/), model: meta['model'].to_s.presence || 'inherit' }
  end

  def description_parts(description)
    sentences = description.split(/(?<=\.)\s+/)
    { purpose: purpose(sentences), guardrails: guardrails(sentences), spawned_by: spawned_by(sentences) }
  end

  # Claude Code reads agent front matter leniently: a description such as
  # "... (on failure: rollback and stop) ..." is not valid YAML, but it is a
  # valid agent. So strict YAML first, then one `key: value` per line.
  def front_matter(text)
    match = text.match(/\A---\s*\n(.*?)\n---/m)
    return {} unless match

    strict = YAML.safe_load(match[1])
    strict.is_a?(Hash) ? strict : {}
  rescue Psych::Exception
    match[1].lines.to_h { |line| line.chomp.split(/:\s*/, 2) }.select { |key, _| key.match?(/\A[a-z_]+\z/) }
  end

  # Agent files are prompts, written for Claude Code; the page shows them as
  # prose, so the brand is spelled as on the site and " - " reads as a colon.
  def purpose(sentences)
    sentences.reject { |s| s.start_with?('Spawned by') || s.match?(GUARDRAIL) }.join(' ')
             .gsub('Spot2fish', 'Spot2Fish').gsub(' - ', ': ')
  end

  # "Never posts anything." / "Read-only; never edits code." become chips.
  def guardrails(sentences)
    sentences.select { |s| s.match?(GUARDRAIL) && !s.start_with?('Spawned by') }
             .map { |s| s.delete_suffix('.') }
  end

  def spawned_by(sentences)
    sentence = sentences.find { |s| s.start_with?('Spawned by') }
    sentence&.delete_prefix('Spawned by ')&.delete_suffix('.')
  end

  def sort_key(agent)
    agent.in_loop? ? [0, agent.loop_order, agent.name] : [1, 0, agent.name]
  end
end

# frozen_string_literal: true

require 'json'
require_relative 'agent_docs'

# What each agent and skill is, and the least it may do. The lists are written
# out on purpose: giving an agent a new power means changing a line here, in
# the same diff, where the reviewer and Scott see it.
RSpec.describe 'Agent and skill definitions' do
  agents = AgentDocs.agents
  skills = AgentDocs.skills

  def named(agents) = agents.map(&:name)

  it 'names every agent and skill after its file, with a description short enough to load' do
    (agents.map { |a| [a, File.basename(a.path, '.md')] } +
     skills.map { |s| [s, File.basename(File.dirname(s.path))] }).each do |doc, file_name|
      expect(doc.name).to eq(file_name), doc.path
      expect(doc.description.length).to be_between(40, 1024), doc.path
      expect(doc.body.strip).not_to be_empty, doc.path
    end
  end

  it 'runs every agent on a model Claude Code knows' do
    expect(agents.map { |a| a.meta['model'] } - %w[inherit sonnet opus haiku]).to be_empty
  end

  describe 'tools' do
    # An agent with no `tools:` line gets every tool, connectors included.
    it 'lists the tools of every agent, all of them known, and never the one that spawns agents' do
      known = %w[Read Grep Glob Bash Edit Write WebSearch WebFetch]
      agents.each do |agent|
        expect(agent.tools).to include('Read'), agent.path
        expect(agent.tools - known).to be_empty, "#{agent.path}: #{agent.tools - known}"
      end
    end

    it 'keeps the read-only reviewers without a tool that writes files' do
      no_write = agents.reject { |a| a.tools.intersect?(%w[Edit Write]) }
      expect(named(no_write)).to eq(%w[blog-critic blog-judge blog-ux-reviewer flag-reviewer-break
                                       privacy-auditor])
    end

    it 'keeps agents that only write reports or drafts without the tool that edits code' do
      reports_only = agents.select { |a| a.tools.include?('Write') && !a.tools.include?('Edit') }
      expect(named(reports_only)).to eq(%w[announcer blog-ideator feedback-analyst flag-reviewer-anglers market-scout
                                           moderation-assistant release-notes-writer skipper-evaluator triager])
    end

    # A page can carry instructions, and a fetch can carry data out. The agents
    # that read Sentry events or reported content are not on this list. The
    # feedback-analyst is, for the App Store reviews feed only.
    it 'gives web access only to the agents whose job is reading the web' do
      web = agents.select { |a| a.tools.intersect?(%w[WebSearch WebFetch]) }
      expect(named(web)).to eq(%w[blog-ideator brainstormer feedback-analyst maintainer market-scout
                                  seo-writer starter-feed-curator])
      expect(AgentDocs.agent('feedback-analyst').prose).to include('fetch a URL (other than the reviews feed above)')
    end
  end

  describe 'who starts what' do
    it 'names a caller for every agent, and that skill really spawns it' do
      agents.each do |agent|
        caller_text = agent.description[/Spawned (?:only )?by (.+)\z/, 1]
        expect(caller_text).not_to be_nil, "#{agent.path}: description does not say who spawns it"
        # Subagents cannot spawn subagents, so the caller is a skill or the
        # orchestrator, never another agent.
        expect(caller_text).not_to match(/\bby the (#{Regexp.union(named(agents))})\b/), agent.path

        named_skills = caller_text.split(/,?\s*never by/).first
                                  .scan(%r{/([a-z][a-z-]+)|the ([a-z]+-[a-z-]+) (?:skills?|and)}).flatten.compact
        named_skills.each { |s| expect(AgentDocs.skill(s).body).to include("`#{agent.name}`"), "#{agent.path}: #{s}" }
        expect(named_skills.any? || caller_text.include?('orchestrator')).to be(true), agent.path
      end
    end

    it 'lists every agent the loop spawns in the cheat sheet, and none that does not exist' do
      sheet = AgentDocs.table(AgentDocs.section('## Spawning cheat sheet')).map { |row| row[1].delete('`') }
      skill_list = AgentDocs.skill('feature-loop').body[/between subagents \((.*?)\)/m, 1].scan(/`([^`]+)`/).flatten
      spawned = agents.select { |a| a.description.include?('orchestrator') }

      expect(sheet - named(agents)).to be_empty
      expect(sheet).to match_array(skill_list)
      expect(named(spawned) - sheet).to be_empty
    end

    it 'keeps the LinkedIn agent out of the feature loop' do
      expect(AgentDocs.section('## Spawning cheat sheet')).not_to include('announcer')
      expect(AgentDocs.playbook.prose).to include('no loop agent spawns the `announcer` or runs `bin/linkedin-post`')
      expect(AgentDocs.agent('announcer').description).to include('never by the feature loop')
    end

    # Without this line Claude may start the skill on its own when a
    # conversation sounds like it.
    it 'lets only Scott start the skills that spend, publish, or run the loop' do
      by_hand = skills.select { |s| s.meta['disable-model-invocation'] == 'true' }
      expect(named(by_hand)).to eq(%w[announce curate-feed eval-skipper feature-loop feedback
                                      mod-queue release-notes seo-refresh triage])
    end

    # Scott asked for this one in plain words on 2026-12-26 (work/decisions.md),
    # so Claude may start it from a topic of Scott's, or on the two days Scott
    # set. Publishing stays Scott's.
    it 'starts a blog post only from Scott or on the set days, and publishes nothing without a yes' do
      skill = skills.find { |s| s.name == 'blog-post' }
      expect(skill.description).to include('Use only when Scott himself gives a topic',
                                           'for the scheduled Monday and Thursday run',
                                           'Never part of the feature loop')
      expect(skill.prose).to include("Never publish either one without Scott's yes", 'needs his own "post it"')
    end

    # Scott asked for this one on 2026-12-28 (work/decisions.md): once a week.
    it 'runs the mutation agent weekly, one file at a time, and leaves the merge to Scott' do
      skill = skills.find { |s| s.name == 'mutation-week' }
      expect(skill).not_to be_nil
      expect(skill.description).to include('scheduled weekly run', 'Never part of the feature loop')
      expect(skill.prose).to include('Scott merges it, never you', 'one file a week')
    end

    # Claude starts this one itself after a prompt edit: Scott chose that on
    # 2026-12-22, for the edited agent only.
    it 'keeps the agent-scenarios runs to what Scott approved' do
      skill = skills.find { |s| s.name == 'agent-scenarios' }
      expect(skill.prose).to include('Scott chose this on 2026-12-22', 'only the agent whose own prompt was edited',
                                     '`none` means stop', 'needs a yes from Scott')
      expect(skill.description).to include('Never on a schedule')
    end

    it 'mentions every skill in CLAUDE.md, where agents look for them' do
      guide = AgentDocs.read('CLAUDE.md')
      missing = named(skills).reject { |name| guide.match?(%r{[`/]#{name}\b}) }
      expect(missing).to be_empty
    end
  end

  describe '.claude/settings.json' do
    settings = JSON.parse(AgentDocs.read('.claude/settings.json'))

    it 'denies force pushes, pushes to main and reading the keys' do
      expect(settings.dig('permissions', 'deny')).to include(
        'Bash(git push --force:*)', 'Bash(git push -f:*)', 'Bash(git push origin main:*)',
        'Read(./config/master.key)', 'Read(./config/credentials/*.key)', 'Read(./.env)', 'Read(./.env.*)'
      )
    end

    # Anything that writes to production, Sentry, GitHub or LinkedIn asks first.
    it 'pre-allows no command that reaches outside the checkout' do
      outside = %r{release-watch|bin/flag|sentry-sync|linkedin|heroku|curl|wget|gh\ |
                   push(?!\ -u\ origin\ card/)|merge|\A\*|Bash\z}x
      expect(settings.dig('permissions', 'allow').grep(outside)).to be_empty
    end
  end
end

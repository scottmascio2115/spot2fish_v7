# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AgentCatalog do
  def write_agent(dir, name, body)
    File.write(File.join(dir, "#{name}.md"), body)
  end

  it 'splits each description into purpose, limits and who spawns it, loop agents first in pipeline order' do
    Dir.mktmpdir do |dir|
      write_agent(dir, 'release-notes-writer', <<~MD)
        ---
        name: release-notes-writer
        description: Drafts release notes for shipped features. Never tags anything. Spawned by the /release-notes skill.
        tools: Read, Write
        model: sonnet
        ---
        Prompt body.
      MD
      write_agent(dir, 'reviewer', <<~MD)
        ---
        name: reviewer
        description: Independently reviews one card's diff. Spawned by the feature-loop orchestrator.
        tools: Read, Grep, Bash
        model: inherit
        ---
      MD
      write_agent(dir, 'developer', "---\nname: developer\ndescription: Implements one card.\n---\n")
      write_agent(dir, 'broken', "no front matter at all\n")

      agents = described_class.all(dir)

      expect(agents.map(&:name)).to eq(%w[developer reviewer release-notes-writer])
      writer = agents.last
      expect(writer).to have_attributes(title: 'Release notes writer',
                                        purpose: 'Drafts release notes for shipped features.',
                                        guardrails: ['Never tags anything'], command: '/release-notes',
                                        tools: %w[Read Write], model_label: 'Sonnet', in_loop?: false)
      expect(agents[1]).to have_attributes(stage: 'Review', model_label: 'Orchestrator model', in_loop?: true,
                                           command: nil)
      expect(agents.first.model).to eq('inherit')
    end
  end

  it 'names the skill command for an agent a skill spawns and tidies its description for the page' do
    Dir.mktmpdir do |dir|
      write_agent(dir, 'flag-reviewer-break', <<~MD)
        ---
        name: flag-reviewer-break
        description: Spot2fish flag review - before a flag moves up a stage. Spawned by the flag-rollout skill.
        ---
      MD

      agent = described_class.all(dir).sole
      expect(agent.command).to eq('/flag-rollout')
      expect(agent.purpose).to eq('Spot2Fish flag review: before a flag moves up a stage.')
    end
  end

  # The page is public, and Scott asked that nobody be told who writes the blog
  # posts (2026-12-26). Every agent the blog workflow spawns stays off it.
  it 'leaves the blog agents off the public page' do
    shown = described_class.all.map(&:name)
    skill = Rails.root.join('.claude/skills/blog-post/SKILL.md').read
    blog_agents = skill.scan(/`(announcer|blog-[a-z-]+)`/).flatten.uniq - ['blog-post']

    expect(blog_agents).to match_array(described_class::UNLISTED)
    expect(shown & blog_agents).to eq([])
  end

  it 'reads the agents the repo ships' do
    agents = described_class.all

    expect(agents.size).to eq(Rails.root.glob('.claude/agents/*.md').size - described_class::UNLISTED.size)
    expect(agents.map(&:title)).to include('QA', 'SEO writer')
  end

  it 'reads front matter that is not strict YAML the way Claude Code does, one key per line' do
    Dir.mktmpdir do |dir|
      write_agent(dir, 'releaser', <<~MD)
        ---
        name: releaser
        description: Merges cards, runs the gate (on failure: rollback and stop). Spawned by the orchestrator.
        tools: Read, Bash
        model: sonnet
        ---
      MD

      agent = described_class.all(dir).sole
      expect(agent).to have_attributes(name: 'releaser',
                                       purpose: 'Merges cards, runs the gate (on failure: rollback and stop).',
                                       stage: 'Release', tools: %w[Read Bash])
    end
  end

  it 'returns nothing for a missing directory or a file without name and description' do
    expect(described_class.all('/nonexistent/agents')).to eq([])

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'bad.md'), "---\nname: [unclosed\n---\n")
      File.write(File.join(dir, 'list.md'), "---\n- just a list\n---\n")
      expect(described_class.all(dir)).to eq([])
    end
  end
end

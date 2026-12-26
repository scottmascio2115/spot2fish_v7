# frozen_string_literal: true

require 'date'
require 'yaml'

# Reads the files that tell the agents what to do (.claude/agents, the skills,
# the playbook) for the contract specs in this folder. Plain Ruby, no Rails:
# lint.yml runs these specs on every pull request, because ci.yml skips a
# change that touches only prompts and docs.
module AgentDocs
  ROOT = File.expand_path('../../..', __dir__)
  PLAYBOOK = 'docs/agent_workflow.md'

  Doc = Data.define(:path, :meta, :body) do
    def name = meta['name']
    def description = meta['description'].to_s
    def tools = meta['tools'].to_s.split(/,\s*/)

    # One paragraph per line and single spaces, so a rule can be matched
    # wherever the prompt happens to wrap.
    def prose = body.gsub(/\s+/, ' ')
  end

  module_function

  def read(path) = File.read(File.join(ROOT, path), encoding: Encoding::UTF_8)

  def glob(pattern) = Dir.glob(pattern, base: ROOT).sort

  def agents = @agents ||= glob('.claude/agents/*.md').map { |path| doc(path) }

  def skills = @skills ||= glob('.claude/skills/*/SKILL.md').map { |path| doc(path) }

  def agent(name) = agents.find { |a| a.name == name } || raise(KeyError, "no agent named #{name}")

  def skill(name) = skills.find { |s| s.name == name } || raise(KeyError, "no skill named #{name}")

  def playbook = @playbook ||= Doc.new(path: PLAYBOOK, meta: {}, body: read(PLAYBOOK))

  # Every file an agent takes instructions from.
  def instructions
    agents + skills + [playbook] +
      %w[docs/untrusted_input.md CLAUDE.md].map { |path| Doc.new(path:, meta: {}, body: read(path)) }
  end

  # Front matter one `key: value` per line, the lenient way Claude Code reads
  # it (AgentCatalog does the same): a colon in a description is not an error.
  def doc(path)
    match = read(path).match(/\A---\n(.*?)\n---\n(.*)\z/m) or raise "#{path}: no front matter"
    meta = match[1].lines.to_h { |line| line.chomp.split(/:\s*/, 2) }
    Doc.new(path:, meta:, body: match[2])
  end

  # The part of the playbook under one heading, up to the next one of the
  # same or a higher level.
  def section(heading_start, body: playbook.body)
    level = heading_start[/\A#+/].size
    body[/^#{Regexp.escape(heading_start)}.*?(?=^\#{1,#{level}} |\z)/m] ||
      raise(KeyError, "no section starting #{heading_start.inspect}")
  end

  # Rows of the first Markdown table in `text`, header and rule dropped.
  def table(text)
    text.lines.drop_while { |l| !l.start_with?('|') }.take_while { |l| l.start_with?('|') }.drop(2).map do |line|
      line.strip.delete_prefix('|').delete_suffix('|').split(/(?<!\\)\|/).map(&:strip)
    end
  end

  # { 'Paused' => 'no', ... } from the table Scott edits.
  def settings = table(section('## Settings')).to_h { |name, value| [name, value] }

  def card_template
    YAML.safe_load(read('work/cards/_template.md')[/\A---\n(.*?)\n---/m, 1], permitted_classes: [Date])
  end

  # The commands a document tells an agent to run: inline code and fenced
  # blocks that start with bin/, as [script, rest of the command].
  def commands(doc)
    spans = doc.body.scan(/(?<!`)`([^`]+)`(?!`)/).flatten.map { |span| span.gsub(/\s+/, ' ') }
    spans += doc.body.scan(/^\s*```\w*\n(.*?)^\s*```/m).flatten.flat_map(&:lines)
    spans.flat_map { |span| span.scan(%r{(?:\A\s*|&& )(bin/[a-z][a-z0-9-]*)(?![\w/])([^&;#]*)}) }
         .map { |script, rest| [script, rest.strip] }
  end
end

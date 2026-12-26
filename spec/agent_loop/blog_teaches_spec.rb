# frozen_string_literal: true

require 'yaml'

# Scott, 2026-12-26: every blog post teaches people something, and doesn't only
# show off what was done. spec/models/blog_post_spec.rb checks the posts; this
# checks that the ones who write and review them are still told so.
RSpec.describe 'Blog posts teach: the instructions' do
  root = File.expand_path('../..', __dir__)

  def section(text, heading) = text[/^#+ #{Regexp.escape(heading)}.*?\n(.*?)(?=^## |\z)/m, 1].to_s

  let(:announcer) { File.read(File.join(root, '.claude/agents/announcer.md')) }
  let(:weekly) { File.read(File.join(root, '.claude/skills/linkedin-weekly/SKILL.md')) }
  let(:voice) { File.read(File.join(root, 'work/announcements/voice.md')) }

  it 'has the announcer decide what the reader learns before it writes' do
    rule = section(announcer, 'What the reader learns')

    expect(rule).to include('Scott, 2026-12-26', 'before you write', 'After reading this, you can')
  end

  it 'has the announcer explain the idea, give something to try, and run its examples' do
    rule = section(announcer, 'What the reader learns')

    expect(rule).to include('without our code', 'numbered steps', 'spec/blog/examples_spec.rb')
  end

  it 'has the weekly run check for it before Scott sees the post' do
    expect(section(weekly, 'Monday 8 AM ET: draft')).to include('What the reader learns', 'spec/blog/examples_spec.rb')
  end

  it 'has the blind reader say what they learned' do
    expect(section(voice, 'Check before showing Scott')).to include('What could you do now that you couldn')
  end
end

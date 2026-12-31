# frozen_string_literal: true

require 'yaml'

# Scott, 2026-12-26: readers should walk away from a blog post impressed, so an
# adversarial agent reads each one and says if it was, and what it learned.
RSpec.describe 'The blog critic' do
  root = File.expand_path('../..', __dir__)
  let(:text) { File.read(File.join(root, '.claude/agents/blog-critic.md')) }
  let(:meta) { YAML.safe_load(text[/\A---\n(.*?)\n---/m, 1]) }
  let(:skill) { File.read(File.join(root, '.claude/skills/blog-post/SKILL.md')) }

  it 'can read and run things, and cannot write, browse or spawn' do
    expect(meta['tools'].split(', ')).to contain_exactly('Read', 'Grep', 'Glob', 'Bash')
    expect(text).to include('You change nothing')
  end

  # Scott, 2026-12-28, after a review spent an hour measuring numbers again.
  it 'judges the writing before the numbers' do
    expect(text).to include('Sense.', 'Flow.', 'Story.', 'Professional.', 'WRITING:')
    expect(text.index('## Does the writing work?')).to be < text.index('## Then try to break it')
    expect(text[/^Pass only if.*$/]).to include('flows and makes sense')
  end

  # Scott, 2026-12-31, after a tangled summary got through every review: "The
  # summary needs to be very strong since its the first thing the user reads".
  it 'reads the title and summary first, on their own, and sends back a weak summary' do
    expect(text).to include('## First, the title and summary', 'SUMMARY:', 'sits directly under the title')
    expect(text.index('## First, the title and summary')).to be < text.index('## Does the writing work?')
    expect(text[/^## First.*?(?=^## )/m]).to include('sends the post back', 'read twice', 'read on')
    expect(text[/^Pass only if.*$/]).to include('the summary is clear and strong')
  end

  it 'takes numbers that are directionally correct, and does not measure them again' do
    expect(text).to include('directionally correct', "Don't rerun test suites", 'within 10 minutes')
    expect(skill).to include('directionally correct', 'after 15 minutes')
  end

  it 'reads as three different people and answers for each' do
    expect(text).to include('The skeptic', 'The learner', 'The hiring manager')
    expect(text).to include('IMPRESSED:', 'LEARNED:', 'STOPPED READING AT:')
  end

  it 'has to name what impressed it, so a polite yes does not count' do
    expect(text).to include('If you cannot quote it, the answer is no')
  end

  it 'checks claims against the repository and runs the examples' do
    expect(text).to include('CLAIMS:', 'spec/blog/examples_spec.rb')
  end

  it 'fails a post that does not sound like Scott, or sounds like AI' do
    expect(text).to include('VOICE:', 'SOUNDS LIKE AI:', 'work/announcements/voice_reference.yml', 'bin/voice-check')
    expect(text[/^Pass only if.*$/]).to include('sounds like Scott', 'no sentence reads as AI')
  end

  it 'never asks for hype or a fact that is not true' do
    expect(text).to include('Never ask for hype', 'work/announcements/voice.md')
  end

  it 'reads every post before Scott does, without the writer\'s reasons, at most twice' do
    step = skill[/^## 4\. Adversarial review\n(.*?)^## /m, 1]

    expect(step).to include('`blog-critic`', 'only the path', 'two rounds', 'Scott')
    expect(skill.index('## 4. Adversarial review')).to be < skill.index('## 8. Give Scott both drafts')
  end
end

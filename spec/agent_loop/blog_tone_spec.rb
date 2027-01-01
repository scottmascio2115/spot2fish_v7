# frozen_string_literal: true

require 'yaml'

# Scott, 2026-12-31, after the New Year post was rewritten: "in the future has
# the blog agents create posts in this new tone. I like it better". bin/voice-check
# measures the paragraphs; this checks that the ones who write, review and
# grade a post are still told about the rest.
RSpec.describe 'The tone of new blog posts: the instructions' do
  root = File.expand_path('../..', __dir__)
  model = '2027-01-01-adversarial-agents.md'

  def section(text, heading) = text[/^## #{Regexp.escape(heading)}.*?\n(.*?)(?=^## |\z)/m, 1].to_s

  read = ->(path) { File.read(File.join(root, path)) }
  let(:tone) { section(read.call('work/announcements/voice.md'), 'The tone') }
  let(:announcer) { read.call('.claude/agents/announcer.md') }
  let(:critic) { read.call('.claude/agents/blog-critic.md') }

  it 'is written down in the voice guide, with the post to copy' do
    expect(tone).to include(model, 'The point comes first', 'one to three sentences', 'End firmly', 'LinkedIn too',
                            'Never claim more than the story shows')
  end

  it 'keeps one idea through a post and answers the reader who disagrees' do
    expect(tone).to include('One idea, all the way through', 'Answer the reader who disagrees', 'No jabs',
                            'Teach from what he does', 'Explain a hard idea with one everyday thing')
    expect(critic).to include('Name the one idea that runs through the post', 'the fairest objection')
  end

  it 'never lets a writer make up how Scott felt' do
    expect(tone).to include('never make one up')
    expect(critic).to include('A feeling needs to come from him')
  end

  it 'has the announcer read that post and open with the point' do
    expect(section(announcer, "Scott's voice")).to include(model, 'the point first', 'a firm ending')
    expect(section(announcer, 'The blog post')).to include('opens with the point')
  end

  it 'has the critic judge it, and not count it as a fault' do
    expect(critic).to include('TONE: <', 'is what he asked for, not a finding')
  end

  it 'keeps that post in the reference, apart from the ones that are measured' do
    expect(YAML.safe_load(read.call('work/announcements/voice_reference.yml'))['tone'])
      .to include("content/blog/#{model}", "work/announcements/#{model}")
  end

  it 'has the grade ask for it, from the summary to the ending' do
    checks = YAML.safe_load(read.call('content/blog/rubric.yml')).flat_map { |category| category['checks'] }
    asks = checks.to_h { |check| check.values_at('key', 'question') }
    expect(asks['opening']).to include('a clear point', 'the story')
    expect(asks['first_hook']).to include('a clear point')
    expect(asks['thread']).to include('one idea')
    expect(asks['ending']).to include('one thing to do')
    expect(asks['gaps']).to include('the fairest objection')
  end
end

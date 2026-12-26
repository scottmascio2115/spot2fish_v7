# frozen_string_literal: true

require 'yaml'

# Scott, 2026-12-26: "I just give you a topic and you write the blog post and
# linked in comment and send it to me for review before publishing either".
RSpec.describe 'A blog post from a topic' do
  root = File.expand_path('../..', __dir__)
  let(:skill) { File.read(File.join(root, '.claude/skills/blog-post/SKILL.md')) }
  let(:meta) { YAML.safe_load(skill[/\A---\n(.*?)\n---/m, 1]) }
  let(:announcer) { File.read(File.join(root, '.claude/agents/announcer.md')) }
  let(:critic) { File.read(File.join(root, '.claude/agents/blog-critic.md')) }

  it 'starts from a topic in plain words, but only from Scott' do
    expect(meta['description']).to include('topic', 'Scott')
    expect(meta).not_to have_key('disable-model-invocation')
    expect(announcer).to include('`topic: <what Scott said>`')
  end

  it 'writes the blog post, has the critic read it, then writes the LinkedIn post, then shows Scott' do
    steps = ['`announcer` with `topic:', '`blog-critic`', '`announcer` with `linkedin', 'Send Scott both']
    places = steps.map { |step| skill.index(step) }

    expect(places).to all(be_an(Integer))
    expect(places).to eq(places.sort)
  end

  it 'has the critic read the LinkedIn post too' do
    expect(critic).to include('LINKEDIN:')
    expect(skill).to include('both drafts')
  end

  it 'publishes neither without his yes to each one' do
    expect(skill).to include('Merging the blog PR is his', 'his own "post it"', 'Never publish either one')
    expect(skill).to include('answers 200')
  end

  it 'never describes something that does not exist' do
    expect(skill).to include('Never write about something we don\'t have')
  end

  it 'is named by the agents it spawns and by CLAUDE.md' do
    expect([announcer, critic].map { |text| text[/^description:.*$/] }).to all(include('blog-post'))
    expect(File.read(File.join(root, 'CLAUDE.md'))).to include('`blog-post`')
  end
end

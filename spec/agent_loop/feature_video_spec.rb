# frozen_string_literal: true

require 'yaml'
require_relative '../../script/agent_loop/flag_rollout'
require_relative 'contracts/agent_docs'

# Scott, 2027-01-02: a video and a LinkedIn post are drafted for each new
# feature anglers see, and he posts them by hand. The made-up data in them has
# to look realistic and must not be offensive in any way.
RSpec.describe 'Feature videos' do
  skill = AgentDocs.skill('feature-video')
  rollout = AgentDocs.skill('flag-rollout')
  tools = Dir.glob(File.join(AgentDocs::ROOT, '{bin/feature-video,script/feature_video/*.{mjs,py,rb,html}}'))

  it 'is the last thing a rollout run does, after every flag has moved' do
    steps = rollout.body.scan(/^(\d+)\. (.+)/).to_h { |n, text| [text, n.to_i] }
    announce = steps.find { |text, _| text.start_with?('**Announce**') }&.last
    expect(announce).to eq(steps.values.max - 1)
    expect(rollout.prose).to include('follow the `feature-video` skill')
  end

  it 'looks for drafts in the folder the skill writes them to' do
    folder = rollout.body[%r{bin/flag announce --drafts ([^\s`]+)}, 1]
    expect(skill.body).to include("`#{folder}/<flag>/`", '`post.md`', '`skipped.md`')
    source = AgentDocs.read('script/agent_loop/flag_rollout.rb')
    expect(source).to include("'{post,skipped}.md'")
  end

  it 'has a start moment in the registry that bin/flag can read' do
    from = YAML.safe_load(AgentDocs.read('docs/feature_flags.yml')).fetch('announce_from')
    expect(Time.iso8601(from)).to be < Time.utc(2027, 1, 3)
  end

  it 'has no way to post: the tools never reach LinkedIn or a real angler' do
    expect(tools.size).to be >= 8
    tools.each { |path| expect(File.read(path)).not_to match(/linkedin\.com|LINKEDIN_|linkedin-post/), path }
    expect(AgentDocs.read('script/feature_video/capture.mjs')).to include('only a local server')
    expect(AgentDocs.read('script/feature_video/angler.rb')).to include('unless Rails.env.development?')
  end

  it 'holds the made-up data to what Scott asked for' do
    expect(skill.prose).to include('it must look realistic and not be offensive in any way', 'no real person')
    expect(skill.prose).to include('Read every line `check` prints')
  end

  it 'keeps the voice Scott picked' do
    expect(AgentDocs.read('script/feature_video/voice.py')).to include('VOICE = "af_heart"')
  end
end

# frozen_string_literal: true

require 'spec_helper'
require 'stringio'
require 'tmpdir'
require_relative '../../script/agent_loop/voice'

RSpec.describe AgentLoop::Voice do
  subject(:voice) { described_class.new }

  def fixture(name) = File.read(File.expand_path("../fixtures/voice/#{name}.md", __dir__), encoding: 'UTF-8')

  def approved(slug) = voice.read(voice.reference_paths.find { |path| path.include?(slug) })

  it 'matches every approved post, and every post and draft that is up or may still go out' do
    paths = (voice.reference_paths + voice.default_paths).uniq
    off = paths.to_h { |path| [path, voice.problems(voice.read(path))] }
    expect(off.reject { |_, list| list.empty? }).to eq({})
  end

  it 'matches a draft in his voice that is not one of the approved posts' do
    expect(voice.problems(fixture('matching-linkedin-unposted'))).to eq([])
  end

  # The first two are the real drafts Scott had rewritten because they read as
  # AI: same story, same facts and length as the approved rollback post.
  {
    'refused-blog-before-voice-guide' => %w[contractions_taken],
    'refused-linkedin-before-voice-guide' => %w[contractions_taken],
    'refused-textbook' => %w[contractions first_person long_words adverbs],
    'refused-one-line-wisdom' => %w[second_person sentence_length short_sentences],
    'refused-cheerful' => %w[contractions first_person second_person exclamations]
  }.each do |name, measures|
    it "refuses #{name.tr('-', ' ')}: #{measures.join(', ')}" do
      expect(voice.problems(fixture(name)).join("\n")).to include(*measures.map { |m| "(#{m} " })
    end
  end

  it 'refuses the first LinkedIn post, written before the voice guide' do
    expect(voice.problems(voice.read('work/announcements/2026-12-19-winter-species-pages.md'))).not_to be_empty
  end

  describe 'an approved post with one habit changed' do
    let(:post) { approved('less-local-compute') }

    {
      contractions_taken: ->(t) { t.gsub("n't", ' not').gsub(/\b(it|that)'s/i, '\1 is').gsub("I'd", 'I would') },
      first_person: ->(t) { t.gsub(/\bI\b/, 'we').gsub(/\bmy\b/i, 'our') },
      second_person: ->(t) { t.gsub(/\b(?:I|agents)\b/, 'you') },
      numbers: ->(t) { t.gsub(described_class::NUMBER, 'several') },
      adverbs: ->(t) { t.gsub(/\b(?:agents|tests|checks)\b/, 'really \0') },
      exclamations: ->(t) { t.gsub(/\.$/, '!') },
      sentence_length: ->(t) { t.gsub(/(?<=[a-z])\. /, ', and ') },
      short_sentences: ->(t) { t.gsub(/((?:[\w'-]+ ){5}[\w'-]+) /, '\1. ') }
    }.each do |measure, change|
      it "names #{measure}" do
        changed = instance_exec(post, &change)
        expect(voice.problems(changed).join("\n")).to include("(#{measure} ")
      end
    end

    it 'names long_words, and counts a repeated topic word once' do
      topic = ' The configuration is a configuration.' * 20
      expect(voice.problems(post + topic).join).not_to include('long_words')
      padding = (1..40).map { |n| "configuration#{'abcdefghij'[n % 10]}#{'klmn'[n / 10]}" }.join(' ')
      expect(voice.problems("#{post} #{padding}").join).to include('(long_words ')
    end
  end

  describe '.prose' do
    it 'keeps only the words a reader sees as his' do
      text = <<~MD
        ---
        title: Front matter
        ---

        # Working title

        ## Post

        I ran `bin/verify` and [it passed](https://example.com/x).

        ![Alt text](/blog/x/01.jpg)

        More: https://www.spot2fish.com/blog/x

        Most viewed Spot2Fish Engineering Blog posts

        1. You and your team
        2. Another title

        #aiagents #rubyonrails

        ## Notes for Scott

        - Internal notes
      MD
      expect(described_class.prose(text).split(/\s*\n\s*/)).to eq(['I ran code and it passed.', 'More:'])
    end

    it "leaves out a LinkedIn post's topic line, but not a first sentence that starts with On" do
      expect(described_class.prose("## Post\n\nOn load testing\n\nI ran it.\n")).to eq('I ran it.')
      expect(described_class.prose("## Post\n\nOn Monday I ran it.\n\nOk.\n")).to start_with('On Monday')
    end

    it 'treats curly and straight apostrophes the same' do
      expect(described_class.prose("I didn\u2019t")).to eq("I didn't")
    end
  end

  it 'says a text is too short to compare instead of passing it' do
    expect(voice.problems("## Post\n\nI didn't.").join).to include('too few to compare')
    expect(voice.problems('').join).to include('too few to compare')
  end

  it 'refuses to run without a reference, so an emptied list cannot turn it off' do
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, 'work/announcements'))
      File.write(File.join(root, described_class::REFERENCE), "approved: []\n")
      expect { described_class.new(root: root).limits }.to raise_error(described_class::Error, /no approved posts/)
    end
  end

  describe '.cli' do
    let(:out) { StringIO.new }

    def cli(*args) = described_class.cli(args, out: out, voice: voice)

    it 'passes on the repository as it is' do
      expect(cli).to eq(0)
      expect(out.string).to include('ok   content/blog/')
    end

    it 'fails on a post out of voice and prints its numbers' do
      expect(cli('spec/fixtures/voice/refused-textbook.md')).to eq(1)
      expect(out.string).to include('FAIL', 'long_words', '0 of 1 match')
    end

    it 'passes a post that quotes a blog post title AiTells would refuse' do
      title = AgentLoop::AiTells.blog_titles(voice.root).find { |t| t.include?('deep dive') }
      Dir.mktmpdir do |dir|
        path = File.join(dir, 'post.md')
        File.write(path, "#{approved('less-local-compute')}\nI called it #{title}.\n")
        expect(cli(path)).to eq(0)
      end
    end

    it 'fails on a phrase AiTells refuses, a missing file and an option' do
      Dir.mktmpdir do |dir|
        path = File.join(dir, 'post.md')
        File.write(path, "#{approved('less-local-compute')}\nIt was a seamless move.\n")
        expect(cli(path)).to eq(1)
      end
      expect(out.string).to include('stock AI word')
      expect(cli('nope.md')).to eq(1)
      expect(cli('--help')).to eq(64)
    end
  end
end

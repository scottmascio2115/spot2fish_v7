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

  it 'counts the sentences of each paragraph, leaving out lists, quotes, headings and code' do
    text = "## Problem\n\nIt broke. I fixed it.\nTwice.\n\n- One. Two.\n\n1. One. Two.\n\n> A. B.\n\n" \
           "```\nA. B.\n```\n\nThen it held."
    expect(described_class.paragraphs(text)).to eq([3, 1])
  end

  # Scott, 2026-12-31: "remove specific dates from the wording [...] the only
  # date should be the created at date".
  describe '.dates' do
    it 'names each date or holiday a reader would see, titles and picture descriptions included' do
      text = "---\ntitle: A Christmas bug\ndate: 2027-01-08\n---\n\nOn Dec. 25th it broke, and on " \
             "New Year\u2019s Eve I ran it.\n\n![Timeline for January 5](/blog/x/1.jpg)" \
             "\n\nFixed on 2027-01-06, back in December."
      expect(described_class.dates(text))
        .to eq(['Christmas', 'Dec. 25th', "New Year's Eve", 'January 5', '2027-01-06', 'December'])
    end

    it 'leaves the post date, code, addresses, notes and plain time words alone' do
      text = "---\ntitle: A bug\ndate: 2027-01-08\ncover: /blog/2027-01-08/1.jpg\n---\n\n## Post\n\nLate one night " \
             'it may march on, 24 minutes later. A few days after that, `2027-01-08` in ' \
             "[a log](https://x.com/2027-01-08).\n\n```\nDecember 25\n```\n\n" \
             "## Notes for Scott\n\n- Planned for January 1"
      expect(described_class.dates(text)).to eq([])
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

    it 'refuses a date in the wording from January 2027 on, and leaves the older posts as they were' do
      Dir.mktmpdir do |dir|
        old, new = %w[2026-12-31-a.md 2027-01-01-a.md].map { |name| File.join(dir, name) }
        [old, new].each { |path| File.write(path, "#{approved('less-local-compute')}\nIt broke on Christmas night.\n") }
        expect(cli(old)).to eq(0)
        expect(cli(new)).to eq(1)
      end
      expect(out.string).to include('names a date in the wording: ', 'Christmas')
    end

    # Scott, 2026-12-31, of the tone with short paragraphs: "I like it better".
    it 'refuses long paragraphs from January 2027 on, except in a post that is not out yet' do
      long = approved('less-local-compute').gsub(described_class::DATE, 'Later')
      Dir.mktmpdir do |dir|
        write = ->(name, text) { File.join(dir, name).tap { |path| File.write(path, text) } }
        expect(cli(write.call('2026-12-31-a.md', long))).to eq(0)
        expect(cli(write.call('2027-01-08-draft.md', long.sub(/\A---\n/, "---\npublished: false\n")))).to eq(0)
        expect(cli(write.call('2027-01-08-a.md', long))).to eq(1)
      end
      expect(out.string).to include('long paragraphs: ')
    end

    it 'reads the title, summary, headings and picture descriptions for stock phrases too' do
      extras = ['summary: A seamless fix', '## A seamless fix', '![A seamless fix](/blog/x/1.jpg)']
      Dir.mktmpdir do |dir|
        codes = extras.map do |extra|
          path = File.join(dir, 'post.md')
          text = voice.read(voice.reference_paths.find do |file|
            file.include?('less-local-compute') && file.include?('blog/')
          end)
          File.write(path, extra.start_with?('summary') ? text.sub(/^summary: .*$/, extra) : "#{text}\n\n#{extra}\n")
          cli(path)
        end
        expect(codes).to eq([1, 1, 1])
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

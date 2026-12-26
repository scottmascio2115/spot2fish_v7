# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('script/agent_loop/ai_tells').to_s
require Rails.root.join('script/agent_loop/voice').to_s

RSpec.describe BlogPost do
  describe 'the posts in content/blog' do
    it 'has at least one published post' do
      expect(described_class.published).not_to be_empty
    end

    it 'gives every post the four sections, complete front matter and images that exist' do
      problems = described_class.all.to_h { |post| [File.basename(post.path), post.problems] }
      expect(problems.reject { |_, list| list.empty? }).to eq({})
    end

    it 'reads as Scott wrote it: none of the phrases that read as AI-written' do
      titles = AgentLoop::AiTells.blog_titles(Rails.root)
      tells = described_class.all.to_h do |post|
        [File.basename(post.path), AgentLoop::AiTells.found(post.body + post.summary, titles: titles)]
      end
      expect(tells.reject { |_, list| list.empty? }).to eq({})
    end

    it 'may link another post by a title the phrase check would refuse' do
      titles = AgentLoop::AiTells.blog_titles(Rails.root)
      title = titles.find { |t| t.include?('deep dive') }
      link = "I wrote about it in [#{title}](/blog/agents-write-github-checks)."
      expect(AgentLoop::AiTells.found(link)).not_to be_empty
      expect(AgentLoop::AiTells.found(link, titles: titles)).to eq([])
    end

    it 'sounds like the posts Scott approved (work/announcements/voice_reference.yml)' do
      voice = AgentLoop::Voice.new
      off = described_class.all.to_h { |post| [File.basename(post.path), voice.problems(post.body)] }
      expect(off.reject { |_, list| list.empty? }).to eq({})
    end

    it 'numbers each post once in the series' do
      positions = described_class.all.filter_map(&:position)
      expect(positions).to eq(positions.uniq)
    end

    it 'never reuses a slug' do
      slugs = described_class.all.map(&:slug)
      expect(slugs).to eq(slugs.uniq)
    end
  end

  describe 'loading' do
    let(:dir) { Dir.mktmpdir }
    let(:body) { BlogPost::SECTIONS.map { |s| "## #{s}\n\ntext\n" }.join("\n") }

    after { FileUtils.remove_entry(dir) }

    def write(name, meta, body)
      File.write(File.join(dir, name), "#{YAML.dump(meta)}---\n\n#{body}\n")
    end

    def meta(slug, date, published: true)
      { 'slug' => slug, 'title' => slug.capitalize, 'date' => date, 'summary' => 's', 'tags' => ['testing'],
        'published' => published }
    end

    it 'lists published posts most recent first, later in the series first on the same day, and hides drafts' do
      write('a.md', meta('older', '2026-12-01'), body)
      write('b.md', meta('newer', '2026-12-10'), body)
      write('c.md', meta('draft', '2026-12-12', published: false), body)
      write('d.md', meta('second', '2026-12-20').merge('position' => 2), body)
      write('e.md', meta('first', '2026-12-30').merge('position' => 1), body)

      write('f.md', meta('same-day-later', '2026-12-20').merge('position' => 3), body)

      expect(described_class.published(dir).map(&:slug)).to eq(%w[first same-day-later second newer older])
      expect { described_class.find_published!('draft', dir) }.to raise_error(ActiveRecord::RecordNotFound)
      expect(described_class.find_published!('older', dir).title).to eq('Older')
    end

    it 'sorts oldest first as the exact reverse, and by views with ties newest first' do
      write('a.md', meta('old', '2026-12-01'), body)
      write('b.md', meta('same-day-1', '2026-12-10').merge('position' => 1), body)
      write('c.md', meta('same-day-2', '2026-12-10').merge('position' => 2), body)
      write('d.md', meta('new', '2026-12-20'), body)
      posts = described_class.published(dir)

      expect(described_class.sorted(posts, 'newest').map(&:slug)).to eq(%w[new same-day-2 same-day-1 old])
      expect(described_class.sorted(posts, 'oldest').map(&:slug)).to eq(%w[old same-day-1 same-day-2 new])
      expect(described_class.sorted(posts, 'views', { 'old' => 9, 'same-day-1' => 3 }).map(&:slug))
        .to eq(%w[old same-day-1 new same-day-2])
    end

    it 'reports a missing section, a bad slug, blank fields and misplaced or missing images' do
      write('a.md', { 'slug' => 'Bad Slug', 'title' => '', 'date' => '2026-12-01', 'summary' => '',
                      'cover' => '/blog/other-post/nope.jpg', 'tags' => ['fishing'], 'published' => true },
            "## Problem\n\nx\n\n## Solution\n\ny\n")
      problems = described_class.all(dir).sole.problems.join("\n")
      expect(problems).to include('slug must be', 'title is missing', 'summary is missing',
                                  'tag fishing is not in BlogPost::TAGS', 'sections must be exactly',
                                  'is not under /blog/Bad Slug/', 'missing from public/')
    end

    it 'wants every post to have a tag' do
      write('a.md', meta('untagged', '2026-12-01').except('tags'), body)
      expect(described_class.all(dir).sole.problems).to eq(['has no tags: add one or more from BlogPost::TAGS'])
    end

    it 'filters by tag and by the words in the title, in any order and case' do
      write('a.md', meta('a', '2026-12-01').merge('title' => 'Roll back first', 'tags' => %w[releases]), body)
      write('b.md', meta('b', '2026-12-02').merge('title' => 'Each Other’s way back', 'tags' => %w[testing]), body)
      posts = described_class.published(dir)
      found = ->(**filter) { described_class.filtered(posts, **filter).map(&:slug) }

      expect(found.call).to eq(%w[b a])
      expect(found.call(query: 'BACK roll')).to eq(%w[a])
      expect(found.call(query: "other's")).to eq(%w[b])
      expect(found.call(query: 'back')).to eq(%w[b a])
      expect(found.call(query: 'back', tag: 'releases')).to eq(%w[a])
      expect(found.call(query: 'trout')).to eq([])
    end

    it 'finds no problems in a complete post without images' do
      write('a.md', meta('fine', '2026-12-01'), body)
      expect(described_class.all(dir).sole.problems).to eq([])
    end

    it 'reads the posts once per process in production' do
      write('a.md', meta('first', '2026-12-01'), body)
      allow(Rails.env).to receive(:production?).and_return(true)
      described_class.instance_variable_set(:@all, nil)

      expect(described_class.all(dir).map(&:slug)).to eq(%w[first])
      write('b.md', meta('second', '2026-12-02'), body)
      expect(described_class.all(dir).map(&:slug)).to eq(%w[first])
    ensure
      described_class.instance_variable_set(:@all, nil)
    end
  end
end

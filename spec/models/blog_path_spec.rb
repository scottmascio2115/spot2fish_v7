# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BlogPath do
  def blog_post(slug, body: 'word')
    BlogPost.new(path: "#{slug}.md", body:,
                 meta: { 'slug' => slug, 'title' => slug, 'date' => '2026-12-01', 'published' => true })
  end

  def path(slug, posts, **meta)
    defaults = { 'slug' => slug, 'title' => slug, 'summary' => 's', 'description' => 'd', 'icon' => 'bolt',
                 'teaser' => 'One. Two.', 'posts' => posts }
    described_class.new(defaults.merge(meta.stringify_keys))
  end

  describe 'the paths in content/blog/paths.yml' do
    it 'names real posts, has complete text and never reuses an address' do
      problems = described_class.all.to_h { |item| [item.slug, item.problems] }
      expect(problems.reject { |_, list| list.empty? }).to eq({})
      expect(described_class.all.map(&:slug)).to eq(described_class.all.map(&:slug).uniq)
    end

    # Scott, 2026-12-27: a path is a journey, step 1 then 2 then 3.
    it 'puts no post in two paths' do
      expect(described_class.shared_posts).to eq([])
    end

    it 'shows at least one path' do
      expect(described_class.published).not_to be_empty
    end
  end

  it 'lists its published posts in reading order and says when more are coming' do
    published = [blog_post('newest'), blog_post('oldest')]
    waiting = path('p', %w[oldest draft newest]).with(published)
    complete = path('p', %w[oldest newest]).with(published)

    expect(waiting.posts.map(&:slug)).to eq(%w[oldest newest])
    expect(waiting).to be_more_coming
    expect(complete).not_to be_more_coming
  end

  it 'hides a path until two of its posts are published' do
    posts = [blog_post('a'), blog_post('b')]
    paths = [path('one', %w[a draft]), path('two', %w[a b])]
    expect(described_class.published(posts, paths).map(&:slug)).to eq(%w[two])
  end

  it 'names a post that two paths list' do
    expect(described_class.shared_posts([path('one', %w[a b]), path('two', %w[b c])])).to eq(%w[b])
  end

  it 'finds the next post, and none after the last' do
    item = path('p', %w[a b]).with([blog_post('a'), blog_post('b')])
    expect(item.after(item.posts.first).slug).to eq('b')
    expect(item.after(item.posts.last)).to be_nil
    expect(item.part(item.posts.last)).to eq(2)
  end

  it 'adds up the reading time of its posts' do
    item = path('p', %w[a b]).with([blog_post('a', body: 'word ' * 400), blog_post('b', body: 'word ' * 20)])
    expect(item.minutes).to eq(3)
  end

  it 'raises not found for an unknown path' do
    expect { described_class.find_published!('nope') }.to raise_error(ActiveRecord::RecordNotFound)
  end

  it 'takes a teaser of one or two sentences and refuses a third, a long one or none' do
    problem = 'teaser must be one or two sentences, 200 characters at most'
    ['One.', 'One. Two!'].each { |teaser| expect(path('p', [], teaser:).problems).to eq([]) }
    ['', 'No full stop', 'One. Two. Three.', "#{'a' * 200}."].each do |teaser|
      expect(path('p', [], teaser:).problems).to eq([problem]), teaser
    end
  end

  it 'reports an unknown post, a post listed twice, a bad slug, an unknown icon and missing text' do
    item = path('Bad Slug', %w[no-such-post no-such-post], title: '', summary: '', description: '', icon: 'nope')
    expect(item.problems).to eq(['slug must be lowercase words joined by dashes', 'icon is not in the icon font',
                                 'title is missing', 'summary is missing', 'description is missing',
                                 'lists a post twice', 'lists no-such-post, which is not a post'])
  end
end

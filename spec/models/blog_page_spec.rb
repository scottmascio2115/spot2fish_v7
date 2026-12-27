# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BlogPage do
  def build(**meta)
    defaults = { 'slug' => 'a-page', 'title' => 'A page', 'summary' => 's', 'date' => '2026-12-12', 'minutes' => 3,
                 'tags' => ['testing'], 'href' => '/faq', 'view_key' => '_a_page' }
    described_class.new(defaults.merge(meta.stringify_keys))
  end

  describe 'the pages in content/blog/pages.yml' do
    it 'has complete entries, and no slug a post already has' do
      problems = described_class.all.to_h { |page| [page.slug, page.problems] }
      expect(problems.reject { |_, list| list.empty? }).to eq({})
      slugs = BlogPost.entries.map(&:slug)
      expect(slugs).to eq(slugs.uniq)
    end

    it 'lists the agentic flow page, counted under the key that page counts its views with' do
      page = described_class.all.find { |item| item.href == '/agentic-flow' }
      expect(page.view_key).to eq(BlogPageView::AGENTIC_FLOW)
    end
  end

  it 'is listed with the published posts, by date, without being a post' do
    allow(described_class).to receive(:all).and_return([build(date: '2020-01-01')])
    expect(BlogPost.entries.map(&:slug)).to eq([*BlogPost.published.map(&:slug), 'a-page'])
    expect(BlogPost.published.map(&:slug)).not_to include('a-page')
  end

  it 'is found by tag and by the words in its title, summary and tag names' do
    pages = [build(title: 'The Loop', summary: 'Hard stops')]
    found = ->(**filter) { BlogPost.filtered(pages, **filter).size }
    expect(found.call(query: 'loop hard TESTING')).to eq(1)
    expect(found.call(tag: 'testing')).to eq(1)
    expect(found.call(tag: 'tdd')).to eq(0)
  end

  it 'sorts by the views of its own key' do
    page = build
    post = BlogPost.published.first
    expect(BlogPost.sorted([post, page], 'views', { '_a_page' => 2, post.slug => 1 })).to eq([page, post])
  end

  it 'reports a bad slug, blank fields, a missing reading time, an unknown tag and an outside address' do
    page = build(slug: 'Bad Slug', title: '', summary: '', view_key: '', minutes: nil, tags: ['fishing'],
                 href: 'https://example.com')
    expect(page.problems).to eq(['title is missing', 'summary is missing', 'view_key is missing',
                                 'slug must be lowercase words joined by dashes',
                                 'minutes must be a whole number above 0',
                                 'href must be a page of this site, like /agentic-flow',
                                 'tag fishing is not in BlogPost::TAGS'])
  end

  it 'reports a page without tags' do
    expect(build(tags: []).problems).to eq(['has no tags: add one or more from BlogPost::TAGS'])
  end
end

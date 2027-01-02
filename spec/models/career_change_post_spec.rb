# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CareerChangePost do
  def build(**meta)
    body = meta.delete(:body) || 'Hi.'
    defaults = { 'slug' => 'x', 'position' => 1, 'date' => Date.new(2027, 1, 8) }
    described_class.new(defaults.merge(meta.stringify_keys), body)
  end

  it 'gives every post a title, a summary and a slug that no 2014 week uses' do
    posts = described_class.all
    expect(posts.map(&:slug) & CareerChangeEntry.all.map(&:slug)).to eq([])
    expect(posts.flat_map { |post| [post.title, post.summary] }).to all(be_present)
    expect(posts.map(&:position)).to eq(posts.map(&:position).uniq.sort)
  end

  it 'reads a post from its Markdown file' do
    Tempfile.create('post') do |file|
      file.write("---\nslug: a-post\ntitle: A post\nposition: 2\npublished: true\ndate: 2027-01-08\n---\n\nOne two.\n")
      file.close
      post = described_class.from_file(Pathname(file.path))
      expect([post.slug, post.date, post.body, post.minutes]).to eq(['a-post', Date.new(2027, 1, 8), 'One two.', 1])
      expect(post).to be_published
    end
  end

  it 'publishes only posts that are finished' do
    expect(described_class.all.select(&:published?).to_h { |post| [post.slug, post.problems] }.compact_blank).to eq({})
  end

  it 'names what a post still needs: a part from Scott, a date, a link that works' do
    body = '**[Scott: how did it feel?]** See [this](/blog/career-change/nope) and [that](/blog/career-change/week-5).'
    expect(build(body:, date: nil).problems).to eq(
      ['Scott still has to write: [Scott: how did it feel?]', 'has no date', 'links nope, which is not published']
    )
    expect(build.problems).to eq([])
  end

  it 'shows an unpublished post in development only' do
    allow(described_class).to receive(:all).and_return([build, build(slug: 'live', position: 2, published: true)])
    expect(described_class.listed.map(&:slug)).to eq(['live'])
    allow(Rails.env).to receive(:development?).and_return(true)
    expect(described_class.listed.map(&:slug)).to eq(%w[x live])
    expect(described_class.find('x').following.slug).to eq('live')
    expect(described_class.find('live').following).to be_nil
    expect(described_class.find('live').previous.slug).to eq('x')
    expect(described_class.find('x').previous).to be_nil
  end
end

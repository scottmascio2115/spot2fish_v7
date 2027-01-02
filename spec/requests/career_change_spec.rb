# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Career change pages (/blog/career-change)' do
  let(:entries) { CareerChangeEntry.all }

  def page = response.parsed_body

  it 'tells the story, with every week behind it in order, for a signed-out visitor' do
    get career_change_path
    expect(response).to have_http_status(:ok)
    expect(page.at_css('h1').text).to include("I didn't know how to code and I didn't know where to fish")
    expect(page.css('.career-story__chapter h2').map(&:text)).to eq(
      ['The trading floor', 'Starting over', 'The app that fizzled out', 'The app that stuck', 'A beginner again',
       'The pages, as I wrote them', 'If you’re where I was']
    )
    weeks = entries.map { |entry| career_change_entry_path(entry.slug) }
    expect(page.css('.career-weeks a').pluck('href')).to eq(weeks)
    expect(page.at_css('.blog-about')).to be_present
  end

  it 'quotes the weeks word for word, and links each quote to its week' do
    get career_change_path
    quotes = page.css('.career-story__quote:has(a[href*="/week-"])').map do |figure|
      [figure.at_css('a')['href'], figure.at_css('blockquote').text.delete('“”')]
    end
    changes = CareerChangeStory::CHANGES.flat_map do |change|
      [change.before, change.after].map { |line| [career_change_entry_path(change.slug), line] }
    end
    expect(quotes.size).to eq(2)
    (quotes + changes).each do |path, line|
      week = CareerChangeEntry.find!(path.split('/').last)
      expect(week.text.squish.downcase).to include(line.downcase.delete_suffix('.'))
    end
  end

  # Red on purpose until Scott has written his parts, so the page can't be
  # merged (which publishes it) with one missing. Don't fill one in for him.
  it 'has nothing left for Scott to write' do
    get career_change_path
    expect(page.css('.career-story__gap').map { |gap| gap.text.squish }).to eq([])
  end

  it "opens the first week with his site's introduction from 2014, and only that one" do
    get career_change_entry_path('week-1')
    expect(page.at_css('.career-change__welcome').text).to include('I am currently an apprentice at Neo Columbus')
    get career_change_entry_path('week-2')
    expect(page.at_css('.career-change__welcome')).to be_nil
  end

  it 'shows each week with nothing lost on the way to the page' do
    entries.each do |entry|
      get career_change_entry_path(entry.slug)
      expect(response).to have_http_status(:ok)
      expect(page.at_css('h1').text.squish).to eq("#{entry.label} “#{entry.quote}”")
      expect(page.at_css('.career-change__body').text.squish).to end_with(entry.text.squish)
      anchors = page.css('.career-change .blog-tags a').pluck('href')
      expect(anchors).to eq(entry.patterns.map { |pattern| "##{pattern.anchor}" })
      expect(anchors.map { |anchor| page.at_css(anchor) }).to all(be_present)
      expect(response.body).to include('"dateCreated":"2014-')
    end
  end

  it 'gives a week the look and the menu of his 2014 site, and nothing else on the blog' do
    get career_change_entry_path('week-5')
    expect(page.css('link[rel="stylesheet"]').pluck('href')).to include(a_string_including('career_2014'))
    expect(page.at_css('.career-2014__now').text).to include("You're reading a page from 2014")
    menu = page.css('.career-2014__weeks a')
    expect(menu.pluck('href')).to eq(entries.map { |entry| career_change_entry_path(entry.slug) })
    expect(menu.map { |link| link.text.squish }).to include('Feb-24 : Feb-28 Week 1', 'March-31 : April-4 Week 6')
    expect(menu.select { |link| link['aria-current'] }.pluck('href')).to eq([career_change_entry_path('week-5')])

    [career_change_path, blog_path].each do |path|
      get path
      expect(response.body).not_to include('career_2014')
    end
  end

  it 'leads from one week to the next, and says when the pages end' do
    get career_change_entry_path('week-1')
    expect(page.at_css('.career-change__next')['href']).to eq(career_change_entry_path('week-2'))
    get career_change_entry_path('weeks-8-11')
    expect(page.at_css('.career-change__next')).to be_nil
    expect(page.at_css('.career-change__nav').text).to include("That's the last page I wrote as an apprentice.")
    chapter = page.at_css('.career-change__nav a')['href']
    get chapter
    expect(page.at_css(chapter[/#.*/]).text).to eq('The app that fizzled out')
  end

  def story_post(position, published: true)
    meta = { 'slug' => "post-#{position}", 'title' => "Post #{position}", 'summary' => 'About it.',
             'position' => position, 'date' => Date.new(2027, 1, position), 'published' => published }
    CareerChangePost.new(meta, 'It happened.')
  end

  it 'keeps a post that is not published out of the site' do
    allow(CareerChangePost).to receive(:all).and_return([story_post(1, published: false)])
    get career_change_path
    expect(page.at_css('#more')).to be_nil
    get career_change_entry_path('post-1')
    expect(response).to have_http_status(:not_found)
  end

  it 'lists its posts on the story, shows each one, counts its views and puts it in the sitemap' do
    posts = [story_post(1), story_post(2)]
    allow(CareerChangePost).to receive(:all).and_return(posts)
    paths = posts.map { |post| career_change_entry_path(post.slug) }
    get career_change_path
    expect(page.css('.career-story__chapter:has(#more) a').pluck('href')).to eq(paths)

    posts.each_with_index do |post, index|
      get paths[index]
      expect(page.at_css('h1').text).to eq(post.title)
      links = page.css('.career-change__nav a').pluck('href')
      expect(links).to eq([paths[index + 1], (paths[index - 1] if index.positive?), career_change_path].compact)
    end
    post career_change_entry_views_path('post-2'), headers: { 'User-Agent' => 'Mozilla/5.0 Safari/605' }
    expect(BlogPageView.totals).to include('career-change/post-2' => 1)
    get '/sitemap.xml'
    expect(response.body).to include(*posts.map { |post| career_change_entry_url(post.slug) })
  end

  it 'sits on the blog index in a section of its own, not among the posts' do
    get blog_path
    expect(page.css('.career-card a').pluck('href')).to eq([career_change_path])
    expect(page.css('.blog-list a, .blog-paths a').pluck('href').grep(/career-change/)).to eq([])
  end

  it 'writes the dates the way a reader says them' do
    helper = ApplicationController.helpers.extend(CareerChangeHelper)
    dates = [entries.first, CareerChangeEntry.find!('week-6')].map { |entry| helper.career_change_dates(entry) }
    expect(dates).to eq(['February 24 to 28, 2014', 'March 31 to April 4, 2014'])
  end

  it 'answers 404 for a week that does not exist' do
    get '/blog/career-change/week-99'
    expect(response).to have_http_status(:not_found)
  end

  it 'is in the sitemap' do
    get '/sitemap.xml'
    expect(response.body).to include(career_change_url, *entries.map { |entry| career_change_entry_url(entry.slug) })
  end

  it 'counts a view of the section and of a week, and shows the count from 100' do
    browser = { 'User-Agent' => 'Mozilla/5.0 (Macintosh) Safari/605' }
    post career_change_views_path, headers: browser
    post career_change_entry_views_path('week-5'), headers: browser
    expect(BlogPageView.totals).to include('career-change' => 1, 'career-change/week-5' => 1)

    get career_change_entry_path('week-5')
    expect(page.at_css('.blog-views')).to be_nil
    allow(BlogPageView).to receive(:total).and_return(100)
    get career_change_entry_path('week-5')
    expect(page.at_css('.blog-views').text).to eq('100 views')
  end

  it 'throttles the view beacon of a week like the rest of the blog' do
    request = Rack::Attack::Request.new(Rack::MockRequest.env_for('/blog/career-change/week-5/views', method: 'POST'))
    expect(Rack::Attack.blog_view_request?(request)).to be(true)
  end
end

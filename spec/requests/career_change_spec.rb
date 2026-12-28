# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Career change pages (/blog/career-change)' do
  let(:entries) { CareerChangeEntry.all }

  def page = response.parsed_body

  it 'lists every week in order, with the introduction from 2014, for a signed-out visitor' do
    get career_change_path
    expect(response).to have_http_status(:ok)
    expect(page.at_css('h1').text).to eq('Well Now I Know')
    weeks = entries.map { |entry| career_change_entry_path(entry.slug) }
    expect(page.css('.career-weeks a').pluck('href')).to eq(weeks)
    expect(page.at_css('blockquote').text).to include('I am currently an apprentice at Neo Columbus')
    expect(page.at_css('.blog-about')).to be_present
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

  it 'leads from one week to the next, and says when the pages end' do
    get career_change_entry_path('week-1')
    expect(page.at_css('.career-change__next')['href']).to eq(career_change_entry_path('week-2'))
    get career_change_entry_path('weeks-8-11')
    expect(page.at_css('.career-change__next')).to be_nil
    expect(page.at_css('.career-change__nav').text).to include("That's the last page I wrote as an apprentice.")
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

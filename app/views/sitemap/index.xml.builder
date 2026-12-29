# frozen_string_literal: true

xml.instruct!
xml.urlset xmlns: 'http://www.sitemaps.org/schemas/sitemap/0.9' do # rubocop:disable Metrics/BlockLength -- the sitemap is one urlset block that lists each group of public pages
  # --- Static public pages ---------------------------------------------------
  add_url = lambda do |loc, changefreq:, priority:, lastmod: Time.current.to_date.iso8601|
    xml.url do
      xml.loc loc
      xml.lastmod lastmod
      xml.changefreq changefreq
      xml.priority priority
    end
  end

  add_url.call(root_url,                changefreq: 'daily',  priority: 1.0)
  add_url.call(fishing_spot_finder_url, changefreq: 'weekly', priority: 0.9)
  add_url.call(public_spots_url,        changefreq: 'daily',  priority: 0.9)
  add_url.call(faq_url,                 changefreq: 'monthly', priority: 0.6)
  add_url.call(agentic_flow_url,        changefreq: 'monthly', priority: 0.4)
  add_url.call(blog_url,                changefreq: 'weekly', priority: 0.4)
  add_url.call(best_times_to_fish_url,  changefreq: 'daily',  priority: 0.8)
  add_url.call(fish_index_url,          changefreq: 'weekly', priority: 0.8)
  add_url.call(ai_fishing_guide_url,    changefreq: 'weekly', priority: 0.7)
  add_url.call("#{root_url.chomp('/')}/terms-and-conditions", changefreq: 'yearly', priority: 0.2)
  add_url.call("#{root_url.chomp('/')}/privacy-policy",       changefreq: 'yearly', priority: 0.2)

  # --- State hubs ------------------------------------------------------------
  @states.each do |state|
    add_url.call(public_spots_state_url(state.parameterize), changefreq: 'weekly', priority: 0.7)
  end

  # --- City hubs -------------------------------------------------------------
  @cities.each do |state, city|
    add_url.call(public_spots_city_url(state.parameterize, city.parameterize),
                 changefreq: 'weekly', priority: 0.6)
  end

  # --- Individual public spots ----------------------------------------------
  @spots.each do |spot|
    add_url.call(public_spot_url(spot.slug), changefreq: 'weekly', priority: 0.6,
                                             lastmod: spot.updated_at.to_date.iso8601)
  end

  # --- Species pages --------------------------------------------------------
  @fish.each do |fish|
    add_url.call(fish_page_url(fish.slug), changefreq: 'monthly', priority: 0.7,
                                           lastmod: fish.updated_at.to_date.iso8601)
  end

  # --- Engineering blog posts -----------------------------------------------
  @blog_paths.each do |path|
    add_url.call(blog_learning_path_url(path.slug), changefreq: 'monthly', priority: 0.4)
  end
  add_url.call(career_change_url, changefreq: 'yearly', priority: 0.4)
  (CareerChangePost.listed + CareerChangeEntry.all).map(&:slug).each do |slug|
    add_url.call(career_change_entry_url(slug), changefreq: 'yearly', priority: 0.3)
  end
  @blog_posts.each do |post|
    add_url.call(blog_post_url(post.slug), changefreq: 'yearly', priority: 0.4, lastmod: post.date.iso8601)
  end
end

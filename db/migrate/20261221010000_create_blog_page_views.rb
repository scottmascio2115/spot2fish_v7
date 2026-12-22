# frozen_string_literal: true

# Blog view counts: one row per visitor per day per blog page (a post's slug,
# or BlogPageView::INDEX for the /blog list). The visitor is a keyed one-way
# hash of the day, IP address and browser, so no IP, cookie or account is
# stored and the same reader can't be linked across days.
#
# New, empty table with no foreign keys: nothing locks an existing table, and
# the release before this one never reads it.
class CreateBlogPageViews < ActiveRecord::Migration[8.0]
  def change
    create_table :blog_page_views do |t|
      t.string :page, null: false, limit: 100
      t.date :viewed_on, null: false
      t.string :visitor_digest, null: false, limit: 64
      t.datetime :created_at, null: false
      t.index %i[page viewed_on visitor_digest], unique: true, name: 'index_blog_page_views_once_a_day'
    end
  end
end

# frozen_string_literal: true

class BlogPost < ApplicationRecord
  validates :title, presence: true
  validates :content, presence: true
  validates :slug, presence: true, uniqueness: true
  validates :published_date, presence: true

  scope :ordered, -> { order(published_date: :desc) }
  scope :published, -> { where('published_date <= ?', Date.today).ordered }

  def to_param
    slug
  end
end

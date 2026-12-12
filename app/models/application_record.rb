# frozen_string_literal: true

class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  # `accepts_image :photo` for a model's uploaded photo or avatar.
  include UploadedImage

  # Engagement mail (welcome, first follower, new comment) is on unless the
  # environment switches it off. Only config/environments/test.rb does: under
  # RSpec it would add a job to every unrelated example. The Playwright journey
  # boot leaves it on, to run those paths for real.
  def self.engagement_mail_enabled?
    Rails.configuration.x.engagement_mail != false
  end
end

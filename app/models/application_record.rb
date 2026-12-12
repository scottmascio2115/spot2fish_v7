# frozen_string_literal: true

class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  # `accepts_image :photo` for a model's uploaded photo or avatar.
  include UploadedImage

  # Engagement mail (welcome, first follower, new comment) is not enqueued while
  # the RSpec suite runs: it would only add a job to every unrelated example.
  # The Playwright journey boot is the test environment too, but it exists to
  # run those paths for real (config/environments/test.rb, E2E_REAL_BACKENDS).
  def self.engagement_mail_enabled?
    !Rails.env.test? || Rails.configuration.x.e2e_real_backends == true
  end
end

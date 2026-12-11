# frozen_string_literal: true

class FeatureAnnouncementMailerPreview < ActionMailer::Preview
  def announce
    FeatureAnnouncementMailer.announce(User.first.id)
  end
end

# http://localhost:3000/rails/mailers

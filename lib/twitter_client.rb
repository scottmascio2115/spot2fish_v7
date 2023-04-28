# frozen_string_literal: true

class TwitterClient
  CONFIG = {
    consumer_key: Rails.application.credentials.TWITTER&.dig(:TWITTER_KEY),
    consumer_secret: Rails.application.credentials.TWITTER&.dig(:TWITTER_SECRET),
    access_token: Rails.application.credentials.TWITTER&.dig(:TWITTER_ACCESS_TOKEN),
    access_token_secret: Rails.application.credentials.TWITTER&.dig(:TWITTER_ACCESS_TOKEN_SECRET)
  }.freeze

  def self.tweet
    new.tweet
  end

  def tweet
    Twitter::REST::Client.new(CONFIG)
  end
end

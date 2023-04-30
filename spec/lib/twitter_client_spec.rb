# frozen_string_literal: true
require "rails_helper"

RSpec.describe TwitterClient do
  subject { described_class }

  describe '.tweet' do
    it 'delegates to the twitter rest client' do
      expect(Twitter::REST::Client).to receive(:new).with(TwitterClient::CONFIG)
      subject.tweet
    end
  end
end


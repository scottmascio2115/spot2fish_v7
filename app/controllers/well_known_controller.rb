# frozen_string_literal: true

# Serves the Apple App Site Association file that makes spot2fish.com links
# open in the iOS app (universal links). Served from a controller rather than
# public/ so it always gets an application/json content type — Apple's CDN
# rejects anything else, and won't follow redirects.
class WellKnownController < ApplicationController
  skip_before_action :authenticate_user!
  skip_before_action :ensure_eula!

  # Content paths that should open in-app. Marketing/SEO pages stay in the
  # browser. Includes Devise confirmation/password links so the email round
  # trip lands back in the app.
  APP_PATHS = [
    '/spots/*',
    '/posts/*',
    '/profiles/*',
    '/trips/*',
    '/catches/*',
    '/trophies/*',
    '/users/confirmation*',
    '/users/password/edit*'
  ].freeze

  def aasa
    details = [{ appIDs: ["#{apple_team_id}.Spot2fish.Spot2fish"], paths: APP_PATHS }]
    render json: { applinks: { apps: [], details: details } }
  end

  private

  def apple_team_id
    ENV['APPLE_TEAM_ID'].presence ||
      Rails.application.credentials.dig(:apple, :team_id) ||
      'TEAMID'
  end
end

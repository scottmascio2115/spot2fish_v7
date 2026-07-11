# frozen_string_literal: true

# Serves the Hotwire Native path configuration: rules the iOS shell fetches at
# launch (with a bundled fallback) to decide how to present each URL — which
# screens open as modals, where pull-to-refresh is disabled, etc. Public JSON:
# the app needs it before any user signs in.
class ConfigurationsController < ApplicationController
  skip_before_action :authenticate_user!
  skip_before_action :ensure_eula!

  MODAL_PATTERNS = [
    '/spots/new$',
    '/spots/[0-9]+/edit$',
    '/trips/new$',
    '/trips/[0-9]+/edit$',
    '/catches/new$',
    '/catches/[0-9]+/edit$',
    '/me/edit$',
    '/users/sign_up$',
    '/users/password/new$'
  ].freeze

  def ios_v1
    render json: {
      settings: {},
      rules: [
        { patterns: ['/new$', '/edit$'], properties: { pull_to_refresh_enabled: false } },
        { patterns: MODAL_PATTERNS, properties: { context: 'modal' } },
        { patterns: ['^/ai/'], properties: { pull_to_refresh_enabled: false } },
        # Map drag would fight the refresh gesture on the public spots map.
        { patterns: ['^/fishing-spots/map$'], properties: { pull_to_refresh_enabled: false } },
        { patterns: ['^/users/sign_in$'], properties: { presentation: 'replace_root', pull_to_refresh_enabled: false } }
      ]
    }
  end
end

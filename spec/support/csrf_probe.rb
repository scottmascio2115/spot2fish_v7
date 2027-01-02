# frozen_string_literal: true

# Records each CSRF verdict an app controller reaches during an example, so
# spec/routing/native_csrf_sweep_spec.rb can tell "refused as forged" apart
# from every other way a request can fail (missing params, 404, a redirect).
# Wraps ApplicationController#verified_request?, the final say for every app
# and Devise controller. Inert for every other spec: it only records.
module CsrfProbe
  def self.verdicts
    Thread.current[:csrf_probe_verdicts] ||= []
  end

  def self.reset
    Thread.current[:csrf_probe_verdicts] = []
  end

  module Recording
    protected

    def verified_request?
      super.tap { |verdict| CsrfProbe.verdicts << verdict if protect_against_forgery? }
    end
  end

  # The routes spec/routing/native_csrf_sweep_spec.rb sweeps, and the lists
  # that say why any state-changing route is left out.
  module Sweep
    NATIVE_UA = 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone'
    ORIGIN = 'http://www.example.com'
    STATE_CHANGING = %w[POST PATCH PUT DELETE].freeze

    # Forms post to controllers that run ApplicationController's CSRF check.
    # These state-changing routes do not, on purpose; a new one must be added
    # here with its reason, or moved under ApplicationController.
    OUTSIDE_APPLICATION_CONTROLLER = {
      'smoke_signups#confirm' => 'ActionController::API for the smoke suite: header token, no cookies, no form',
      'smoke_signups#destroy' => 'ActionController::API for the smoke suite: header token, no cookies, no form'
    }.freeze

    # Controllers that skip CSRF on purpose, so a browser request is not
    # refused. Development-only routes are not drawn in the test app.
    NO_CSRF_BY_DESIGN = {
      'dev_sessions#create' => 'development-only passwordless login; not routed in production',
      'agentic_flows#view' => 'the same view-count beacon, from /agentic-flow',
      'blog#view' => 'blog view-count beacon: sendBeacon carries no token and the page is publicly cached; ' \
                     'it only adds a deduplicated daily count (BlogPageView)',
      'career_change#view' => 'the same view-count beacon, from /blog/career-change',
      'unsubscribes#create' => 'RFC 8058 one-click unsubscribe: mail providers post it with no session or CSRF ' \
                               'token; the signed token in the URL is the credential'
    }.freeze

    # Rails' own state-changing routes (direct uploads, Action Mailbox) are
    # left out: no page in the app posts to them.
    def self.state_changing_app_routes
      RouteCoverage.entries.select do |entry|
        STATE_CHANGING.include?(entry.verb) && !RouteCoverage.framework?(entry.key)
      end
    end

    def self.entries
      state_changing_app_routes.select { |entry| application_controller?(entry.key) }
    end

    def self.application_controller?(key)
      controller = "#{key.split('#').first.camelize}Controller".safe_constantize
      controller.present? && controller <= ApplicationController
    end
  end
end

ApplicationController.prepend(CsrfProbe::Recording)

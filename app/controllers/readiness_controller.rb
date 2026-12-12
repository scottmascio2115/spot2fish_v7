# frozen_string_literal: true

# GET /up/ready: is everything this release depends on working? Read by the
# post-deploy gate (bin/post-deploy-check) and, every 15 minutes, by the
# production monitor (bin/production-monitor), neither of which has a login.
#
# So the answer is public and carries no data: 200 with one status word per
# dependency, or 503 with the names of the failing ones. No counts, no error
# text, no hostnames (see lib/readiness.rb). It cannot be used to load the
# database either: the answer is computed at most once every few seconds
# whoever asks, and Rack::Attack caps how often one address may ask.
#
# Inherits from ActionController::Base like the /up health check: no session,
# no sign-in, no terms gate. Never cached downstream, so a proxy cannot answer
# for a release that has gone unhealthy.
class ReadinessController < ActionController::Base # rubocop:disable Rails/ApplicationController -- no session or sign-in, like /up
  def show
    response.headers['Cache-Control'] = 'no-store'
    response.headers['X-Robots-Tag'] = 'noindex'
    report = Readiness.report

    if report.ready?
      render json: { status: 'ok', checks: report.checks }
    else
      render json: { status: 'degraded', failing: report.failing }, status: :service_unavailable
    end
  end
end

# frozen_string_literal: true

# GET /up/revision: which commit is answering. Read by the post-deploy gate
# (bin/post-deploy-check) to confirm the release it just shipped is the one
# serving traffic. The repository is public, so a commit sha tells a visitor
# nothing they could not already read; nothing else is exposed.
#
# Inherits from ActionController::Base like the /up health check: no session,
# no sign-in, no terms gate. Never cached, so a proxy cannot answer for a
# release that is gone.
class RevisionsController < ActionController::Base # rubocop:disable Rails/ApplicationController -- no session or sign-in, like /up
  def show
    response.headers['Cache-Control'] = 'no-store'
    response.headers['X-Robots-Tag'] = 'noindex'
    render json: { revision: AppRevision.current }
  end
end

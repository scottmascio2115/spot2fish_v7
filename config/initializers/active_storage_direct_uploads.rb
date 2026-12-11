# frozen_string_literal: true

# Rails mounts POST /rails/active_storage/direct_uploads in every app, and the
# stock controller has no authentication: anyone holding a CSRF token (the
# public landing page hands one out) can mint blob records and signed upload
# URLs for the production storage container. Spot2Fish never uses direct
# uploads — photos and avatars arrive through ordinary form posts, where they
# are moderated — so close the endpoint. Serving blobs is unaffected.
#
# If a feature ever needs direct uploads, replace this with an authenticated
# check instead of deleting it.
Rails.application.config.to_prepare do
  ActiveStorage::DirectUploadsController.before_action { head :not_found }
end

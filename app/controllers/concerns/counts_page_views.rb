# frozen_string_literal: true

# Answers the view-count beacon a public page sends after it loads
# (blog_view_controller.js) by adding a BlogPageView. Used by the engineering
# pages: the blog and /agentic-flow. The including controller skips CSRF for
# its beacon action (navigator.sendBeacon can't carry a token), and
# rack_attack.rb caps the beacons per address.
module CountsPageViews
  extend ActiveSupport::Concern

  private

  # Always 204, so the answer says nothing about whether the view counted.
  def count_page_view(page)
    BlogPageView.record(page:, ip: request.remote_ip, user_agent: request.user_agent) if countable_view?
    head :no_content
  end

  # Not bots, not admins (Scott reading his own pages), and not a browser
  # asking not to be tracked (the privacy policy honours Do Not Track and
  # Global Privacy Control).
  def countable_view?
    !current_user&.admin? && !BlogPageView.bot?(request.user_agent) && !privacy_signal?
  end
end

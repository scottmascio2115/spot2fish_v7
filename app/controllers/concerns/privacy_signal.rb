# frozen_string_literal: true

# Whether the browser asks not to be tracked, with Do Not Track or Global
# Privacy Control (S2F-170). The privacy policy honours both. Read from the
# request headers: the policy speaks of what the browser sends.
module PrivacySignal
  extend ActiveSupport::Concern

  # The request headers the answer depends on.
  HEADERS = %w[DNT Sec-GPC].freeze

  included do
    helper_method :privacy_signal?
    before_action :vary_on_privacy_signal
  end

  private

  def privacy_signal?
    HEADERS.any? { |name| request.headers[name] == '1' }
  end

  # A page leaves analytics out for a browser that sends a signal, so a stored
  # copy only serves requests that agree on it. On every response, not only the
  # publicly cached ones: Back reuses a "private, revalidate" copy without
  # asking the server, and only Vary stops that. Before the action, so error
  # pages and 304s carry it too. Appends; Rails adds its own names later.
  def vary_on_privacy_signal
    response.headers['Vary'] = [response.headers['Vary'].presence, *HEADERS].compact.join(', ')
  end
end

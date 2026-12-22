# frozen_string_literal: true

# Whether the browser asks not to be tracked, with Do Not Track or Global
# Privacy Control (S2F-170). The privacy policy honours both. Read from the
# request headers: the policy speaks of what the browser sends.
module PrivacySignal
  extend ActiveSupport::Concern

  # The request headers the answer depends on. A page that a shared cache may
  # keep names them in Vary (BasePublicController).
  HEADERS = %w[DNT Sec-GPC].freeze

  included { helper_method :privacy_signal? }

  private

  def privacy_signal?
    HEADERS.any? { |name| request.headers[name] == '1' }
  end
end

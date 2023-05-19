# frozen_string_literal: true

module ApplicationHelper
  def bootstrap_alert_class(type)
    case type
    when "notice"
      "success"
    when "alert"
      "danger"
    when "warning"
      "warning"
    else
      "info"
    end
  end
end

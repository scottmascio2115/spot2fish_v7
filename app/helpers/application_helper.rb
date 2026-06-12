# frozen_string_literal: true

module ApplicationHelper
  def flash_css_class(type)
    case type
    when 'notice'
      'success'
    when 'alert', 'error'
      'error'
    when 'warning'
      'warning'
    else
      'info'
    end
  end
end

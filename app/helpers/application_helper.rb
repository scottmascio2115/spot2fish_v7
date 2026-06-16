# frozen_string_literal: true

module ApplicationHelper
  # Round avatar for a user: their uploaded photo, or an initial fallback.
  def avatar_tag(user, size: 40)
    dimension = "width:#{size}px;height:#{size}px"
    if user.avatar.attached?
      image_tag user.avatar, class: 'm3-avatar', style: dimension, alt: user.name
    else
      content_tag(:span, user.name.first.upcase,
                  class: 'm3-avatar m3-avatar--initial',
                  style: "#{dimension};line-height:#{size}px;font-size:#{(size * 0.45).round}px",
                  'aria-hidden': true)
    end
  end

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

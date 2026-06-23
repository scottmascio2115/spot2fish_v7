# frozen_string_literal: true

module ApplicationHelper
  # Round avatar for a user: their uploaded photo, or a silhouette fallback.
  def avatar_tag(user, size: 40)
    dimension = "width:#{size}px;height:#{size}px"
    if user.avatar.attached?
      image_tag user.avatar, class: 'm3-avatar', style: dimension, alt: user.name
    else
      content_tag(:span, class: 'm3-avatar m3-avatar--placeholder',
                         style: "#{dimension};font-size:#{(size * 0.62).round}px",
                         'aria-hidden': true, title: user.name) do
        m3_icon('person', css: 'm3-avatar__icon')
      end
    end
  end

  # Badge marking a curated, system-run account as an official Spot2Fish Guide.
  # Renders nothing for ordinary anglers, nor for the founder (who wears the
  # founder badge instead, so a single chip shows rather than two).
  def guide_badge(user)
    return if user.founder?
    return unless user.official?

    content_tag(:span, class: 'm3-chip m3-chip--guide', title: 'Official Spot2Fish account') do
      safe_join([m3_icon('verified'), 'Spot2Fish Guide'], ' ')
    end
  end

  # Unique badge marking the Spot2Fish founder's account. Renders nothing for
  # everyone else.
  def founder_badge(user)
    return unless user.founder?

    content_tag(:span, class: 'm3-chip m3-chip--founder', title: 'Spot2Fish founder') do
      safe_join([m3_icon('workspace_premium'), 'Founder'], ' ')
    end
  end

  # True when a Cloudflare Turnstile site key is configured — gates rendering of
  # the widget and its loader script so dev/test (no keys) stay friction-free.
  def turnstile_configured?
    TurnstileVerifier.configured?
  end

  def turnstile_site_key
    TurnstileVerifier.site_key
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

  # Has the viewer already reported this record? Memoized per request and grouped
  # by reportable type, so a page of cards costs one query per type instead of
  # one `reports.exists?` per card (avoids an N+1 in the feed/discover cards).
  def reported_by_current_user?(reportable)
    return false unless current_user

    @reported_ids ||= Hash.new do |cache, type|
      cache[type] = current_user.reports.where(reportable_type: type).pluck(:reportable_id).to_set
    end
    @reported_ids[reportable.class.name].include?(reportable.id)
  end

  # Does the viewer already follow this author? Memoized per request so a page of
  # author bylines costs a single `following.ids` query instead of one
  # `following?` lookup per card.
  def following_author?(author)
    return false unless current_user

    @following_author_ids ||= current_user.following.ids.to_set
    @following_author_ids.include?(author.id)
  end
end

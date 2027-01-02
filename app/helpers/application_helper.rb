# frozen_string_literal: true

module ApplicationHelper
  # True when the current controller/action has an Abraham onboarding tour
  # defined (config/tours/<controller>/<action>.<locale>.yml). Lets the app
  # variant load the Shepherd runtime only where a tour actually runs, rather
  # than on every page — loading it inside a form modal's webview breaks the
  # native map-picker XCUITest's field reads (see SpotCreationUITests).
  def page_has_onboarding_tour?
    return false if controller_path.blank? || action_name.blank?

    Rails.root.glob("config/tours/#{controller_path}/#{action_name}.*.yml").any?
  end

  # Whether to render the onboarding tour for this request: a signed-in angler,
  # with the master switch on (config/initializers/abraham.rb). Never for the
  # automated smoke-test account: the tour is a modal overlay that intercepts
  # every click, and completing it writes a row, while the production smoke
  # suite (e2e/) must stay read-only.
  def show_onboarding_tour?
    user_signed_in? && Rails.configuration.x.onboarding_tour_enabled && !current_user.smoke_test?
  end

  # Form pages hide the "Mark Spot" FAB: in the native app they present as
  # modals whose bottom edge holds the save button, and on the web the FAB
  # would float over long forms for no benefit mid-edit.
  MARK_SPOT_FAB_HIDDEN_ACTIONS = %w[new edit create update].freeze

  # The persistent "Mark Spot" FAB (one-tap GPS spot create) follows the
  # signed-in angler to every page except forms and Skipper chat (its composer
  # owns the bottom edge). Suspended posters can't create spots at all
  # (SpotsController#block_suspended_poster), so they never see it. A page can
  # leave it out with `content_for :no_mark_spot_fab, 'true'` (the bite page,
  # where it would lie over the species buttons).
  def show_mark_spot_fab?
    return false unless user_signed_in?
    return false if current_user.posting_suspended?
    return false if controller_path == 'ai' || content_for?(:no_mark_spot_fab)

    MARK_SPOT_FAB_HIDDEN_ACTIONS.exclude?(action_name)
  end

  # Content types browsers can't render natively (HEIC/HEIF is the iPhone
  # default). We transcode these to JPEG on display.
  NON_WEB_IMAGE_TYPES = %w[image/heic image/heif].freeze

  # Returns something `image_tag` can render: for HEIC/HEIF uploads, an on-the-fly
  # JPEG variant (optionally size-capped); for already web-friendly formats
  # (jpeg/png/webp/gif) the attachment itself, so we don't reprocess them.
  def web_image(attachment, resize_to_limit: nil)
    return attachment unless attachment.respond_to?(:content_type)
    return attachment unless NON_WEB_IMAGE_TYPES.include?(attachment.content_type)

    options = { format: :jpg }
    options[:resize_to_limit] = resize_to_limit if resize_to_limit
    attachment.variant(**options)
  end

  # Renders a content photo that opens full-screen when clicked (or Enter'd).
  # Wraps web_image (HEIC->JPEG) and wires the lightbox Stimulus controller,
  # which lives on <body>.
  def zoomable_image_tag(attachment, resize_to_limit: [1600, 1600], **options)
    options[:class]    = [options[:class], 'm3-zoomable'].compact.join(' ')
    options[:tabindex] = 0
    options[:role]     = 'button'
    # Lazy-load + async-decode so a feed/profile full of photos doesn't make
    # WebKit decode every full-size image at once — that memory pressure (see
    # WKWebView "markAllLayersVolatile") drops images as broken in the iOS shell.
    options[:loading]  ||= 'lazy'
    options[:decoding] ||= 'async'
    options[:data] = (options[:data] || {}).merge(action: 'click->lightbox#open keydown.enter->lightbox#open')
    image_tag web_image(attachment, resize_to_limit: resize_to_limit), **options
  end

  # Round avatar for a user: their uploaded photo, or a silhouette fallback.
  def avatar_tag(user, size: 40)
    dimension = "width:#{size}px;height:#{size}px"
    return avatar_placeholder(user, dimension, size) unless user.avatar.attached?

    image_tag web_image(user.avatar, resize_to_limit: [size * 3, size * 3]),
              class: 'm3-avatar', style: dimension, alt: user.name,
              loading: 'lazy', decoding: 'async'
  end

  # Silhouette fallback shown when a user has no uploaded avatar.
  def avatar_placeholder(user, dimension, size)
    content_tag(:span, class: 'm3-avatar m3-avatar--placeholder',
                       style: "#{dimension};font-size:#{(size * 0.62).round}px",
                       'aria-hidden': true, title: user.name) do
      m3_icon('person', css: 'm3-avatar__icon')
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

  # Frame wrapper for the new/edit form pages (spots, catches, trips): a
  # turbo-frame on web (forms load inline into the index pages), but bare
  # content for the native app, where these pages present as modals and the
  # save redirect (recede) must happen at page level — a frame would swallow
  # it into Turbo's frame-missing path.
  def app_aware_frame_tag(*, &)
    return capture(&) if turbo_native_app?

    turbo_frame_tag(*, &)
  end

  # Gates the Google Maps JS loader: the New/Edit spot map (spots pages) and
  # the feed's Public Spots tab (Places Autocomplete on the location search).
  # Everywhere else skips the script — it costs API quota per load. The iOS
  # shell uses a native MapKit picker on spots pages instead (bridge--map-picker),
  # but keeps Places Autocomplete on the feed's public-spots search.
  def google_maps_needed?
    return false if turbo_native_app? && controller_name == 'spots'

    controller_name == 'spots' ||
      (controller_name == 'feed' && params[:type] == 'public_spots')
  end

  # The flash entries that are words for the angler. The rest are signals
  # between actions (quick_marked, marked_near, first_create, Devise's
  # timedout) and must never be printed: marked_near holds a position.
  def flash_messages = flash.to_h.slice('notice', 'alert', 'error', 'warning')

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

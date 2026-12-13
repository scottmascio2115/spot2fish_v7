# frozen_string_literal: true

# Anglers directory (index), public angler profiles (show), and editing your
# own profile (edit/update).
class ProfilesController < ApplicationController
  include RankingSeed

  # The flag that shows each Emails switch on /me/edit, in form order. The view
  # and profile_params both read email_switches, so they cannot disagree.
  EMAIL_SWITCH_FLAGS = { 'winback' => :winback_email, 'trophy_beaten' => :trophy_beaten_notice }.freeze

  # Anglers directory: rank every other angler as a "who's who" browse
  # (popularity- and profile-richness-led), so ghost accounts sink to the bottom.
  # With a `q`, switch to a fuzzy name search ordered best-match first instead.
  before_action :page_unless_paging, only: :index

  def index
    @query = params[:q].to_s.strip
    @users = Kaminari.paginate_array(ordered_anglers).page(params[:page]).per(30)
    @angler_stats = directory_stats(@users)
  end

  # URL for the next infinite-scroll page, carrying the active search query so
  # appended pages stay filtered. nil on the last page (sentinel renders nothing).
  helper_method def profiles_next_url
    return unless @users.next_page

    profiles_path(page: @users.next_page, q: @query.presence)
  end

  def show
    @user = find_profile_user
    # A blocked angler's profile renders header-only (no activity), with an
    # Unblock control in place of the follow button.
    @blocked = current_user.blocked?(@user)
    @timeline = ProfileTimeline.new(@user, type: params[:type])
    @profile_type = @timeline.type
    @items = paginated_timeline_items
    @comment_preload = CommentPreload.new(@items, viewer: current_user)
  end

  def followers
    @user = find_profile_user
    @heading = 'Followers'
    @empty_message = 'No followers yet.'
    @users = @user.followers.with_attached_avatar.order(:created_at).page(params[:page]).per(30)
    @angler_stats = directory_stats(@users)
    render :connections
  end

  def following
    @user = find_profile_user
    @heading = 'Following'
    @empty_message = 'Not following anyone yet.'
    @users = @user.following.with_attached_avatar.order(:created_at).page(params[:page]).per(30)
    @angler_stats = directory_stats(@users)
    render :connections
  end

  def edit
    @user = current_user
  end

  def update
    @user = current_user
    if @user.update(profile_params.except(:default_avatar))
      apply_default_avatar
      # /me/edit presents as a modal in the iOS shell; refresh dismisses it
      # there and is a plain redirect on web.
      refresh_or_redirect_to profile_path(@user), notice: 'Profile updated.'
    else
      render :edit, status: :unprocessable_content
    end
  end

  private

  # An angler who has blocked the viewer looks exactly like an angler who
  # doesn't exist (same response as an unknown id), so a block can't be told
  # apart from a missing account. One-directional on purpose: the blocker
  # still opens the blocked angler's header-only profile, which is where the
  # Unblock control lives. Admins keep full access (moderation).
  def find_profile_user
    user = User.find(params[:id])
    raise ActiveRecord::RecordNotFound if !current_user.admin? && user.blocked?(current_user)

    user
  end

  def paginated_timeline_items
    items = @blocked ? [] : @timeline.items
    Kaminari.paginate_array(items).page(params[:page]).per(20)
  end

  # Every other real angler, ordered for the directory: a fuzzy name search
  # (best-match first) when `q` is present, otherwise the "who's who" ranking.
  def ordered_anglers
    exclude = current_user.blocked_either_way_ids + [current_user.id]
    candidates = User.real.where.not(id: exclude).with_attached_avatar.to_a
    return AnglerSearch.call(candidates, @query) if @query.present?

    AnglerRanker.rank(candidates, viewer: current_user, seed: ranking_seed, profile: :directory)
  end

  # Attach a preset avatar the user picked from the gallery. An uploaded file in
  # the same submit wins (it's already attached by the update above), and an
  # unknown/forged key is ignored by DefaultAvatars.attach.
  def apply_default_avatar
    key = params.dig(:user, :default_avatar)
    return if key.blank? || @user.avatar.attached?

    DefaultAvatars.attach(@user, key)
  end

  # Aggregate counts for a page of anglers, batched into four grouped queries so
  # the directory cards can show rich stats without an N+1 per row.
  def directory_stats(users)
    AnglerStats.for(users)
  end

  # Segments for the content-type segmented control (see shared/_content_filter).
  # Active state comes from @profile_type (set by ProfileTimeline in #show).
  helper_method def profile_filter_segments(user)
    [
      %w[all All dynamic_feed],
      %w[posts Posts article],
      %w[spots Spots location_on],
      %w[catches Catches phishing]
    ].map do |value, label, icon|
      { label: label, icon: icon, active: @profile_type == value,
        url: profile_path(user, type: (value unless value == 'all')) }
    end
  end

  # Email types whose switch this member sees, in form order.
  def email_switches
    @email_switches ||= EMAIL_SWITCH_FLAGS.select { |_type, flag| FeatureFlag.enabled?(flag, current_user) }.keys
  end
  helper_method :email_switches

  # An email switch only reaches the model while its flag is on for this member
  # (the flag that renders it), and only for known types.
  def profile_params
    permitted = [:display_name, :bio, :avatar, :default_avatar, :experience_level,
                 :favorite_species, :home_water, { fishing_styles: [] }]
    permitted << { email_preferences: email_switches } if email_switches.any?
    params.require(:user).permit(*permitted)
  end
end

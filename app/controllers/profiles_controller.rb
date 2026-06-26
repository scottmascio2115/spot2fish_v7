# frozen_string_literal: true

# Anglers directory (index), public angler profiles (show), and editing your
# own profile (edit/update).
class ProfilesController < ApplicationController
  include RankingSeed

  # Anglers directory: rank every other angler as a "who's who" browse
  # (popularity- and profile-richness-led), so ghost accounts sink to the bottom.
  # With a `q`, switch to a fuzzy name search ordered best-match first instead.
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
    @user = User.find(params[:id])
    @timeline = ProfileTimeline.new(@user, type: params[:type])
    @profile_type = @timeline.type
    @items = Kaminari.paginate_array(@timeline.items).page(params[:page]).per(20)
  end

  def followers
    @user = User.find(params[:id])
    @heading = 'Followers'
    @empty_message = 'No followers yet.'
    @users = @user.followers.order(:created_at).page(params[:page]).per(30)
    @angler_stats = directory_stats(@users)
    render :connections
  end

  def following
    @user = User.find(params[:id])
    @heading = 'Following'
    @empty_message = 'Not following anyone yet.'
    @users = @user.following.order(:created_at).page(params[:page]).per(30)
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
      redirect_to profile_path(@user), notice: 'Profile updated.'
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private

  # Every other real angler, ordered for the directory: a fuzzy name search
  # (best-match first) when `q` is present, otherwise the "who's who" ranking.
  def ordered_anglers
    candidates = User.real.where.not(id: current_user.id).with_attached_avatar.to_a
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
    ids = users.map(&:id)
    {
      followers: Follow.where(followed_id: ids).group(:followed_id).count,
      following: Follow.where(follower_id: ids).group(:follower_id).count,
      public_spots: Spot.public_spots.joins(:user_spots)
                        .where(user_spots: { user_id: ids }).group('user_spots.user_id').count,
      public_catches: Catch.shared_publicly.where(user_id: ids).group(:user_id).count
    }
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

  def profile_params
    params.require(:user).permit(:display_name, :bio, :avatar, :default_avatar, :experience_level,
                                 :favorite_species, :home_water, fishing_styles: [])
  end
end

# frozen_string_literal: true

# Anglers directory (index), public angler profiles (show), and editing your
# own profile (edit/update).
class ProfilesController < ApplicationController
  def index
    @users = User.where.not(id: current_user.id)
                 .order(:email)
                 .page(params[:page]).per(30)
  end

  def show
    @user = User.find(params[:id])
    @items = profile_items(@user)
  end

  def followers
    @user = User.find(params[:id])
    @heading = 'Followers'
    @empty_message = 'No followers yet.'
    @users = @user.followers.order(:email).page(params[:page]).per(30)
    render :connections
  end

  def following
    @user = User.find(params[:id])
    @heading = 'Following'
    @empty_message = 'Not following anyone yet.'
    @users = @user.following.order(:email).page(params[:page]).per(30)
    render :connections
  end

  def edit
    @user = current_user
  end

  def update
    @user = current_user
    if @user.update(profile_params)
      redirect_to profile_path(@user), notice: 'Profile updated.'
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private

  # A user's public timeline: their posts and public spots, newest first.
  def profile_items(user)
    posts = user.posts.not_under_review.includes(:user).with_attached_photo.to_a
    spots = user.spots.public_spots.not_under_review.to_a
    (posts + spots).sort_by(&:created_at).reverse
  end

  def profile_params
    params.require(:user).permit(:display_name, :bio, :avatar)
  end
end

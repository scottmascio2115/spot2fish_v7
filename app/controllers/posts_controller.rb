# frozen_string_literal: true

# User-authored feed posts: create from the feed composer, view permalink, and
# delete your own.
class PostsController < ApplicationController
  before_action :set_viewable_post, only: %i[show]
  before_action :set_post, only: %i[destroy]
  before_action :require_author, only: %i[destroy]
  before_action :block_suspended_poster, only: %i[create]

  def show; end

  def create
    @post = current_user.posts.build(post_params)
    if @post.save
      UnfurlLinkJob.perform_later(@post.id) if @post.link_provider == 'web'
      respond_with_shared_post
    else
      respond_with_invalid_post
    end
  end

  def destroy
    @post.destroy
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to feed_path, notice: 'Post deleted.' }
    end
  end

  private

  def respond_with_shared_post
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to feed_path, notice: 'Post shared.' }
    end
  end

  def respond_with_invalid_post
    respond_to do |format|
      format.turbo_stream { render :create, status: :unprocessable_content }
      format.html { redirect_to feed_path, alert: @post.errors.full_messages.to_sentence }
    end
  end

  def set_post
    @post = Post.find(params[:id])
  end

  # Only the author deletes a post. Anyone else is told so: answering "Post
  # deleted." (or a Turbo Stream that removes the card) would claim something
  # that did not happen. The delete button submits from the feed, where a
  # Turbo Stream request gets the flash in place (as TripsController does).
  def require_author
    return if @post.user_id == current_user.id

    message = 'You can only delete your own posts.'
    respond_to do |format|
      format.turbo_stream do
        flash.now[:alert] = message
        render turbo_stream: turbo_stream.prepend('flash', partial: 'layouts/flash_messages'),
               status: :forbidden
      end
      format.html { redirect_to feed_path, alert: message }
    end
  end

  # Viewing a post permalink: a reported post is hidden from everyone but its
  # author and admins until an admin reviews it, so direct links can't reach it.
  # Either side of a block gets the missing-record response instead.
  def set_viewable_post
    @post = Post.find(params[:id])
    hide_from_blocked!(@post.user_id)
    return if !@post.under_review? || @post.user_id == current_user.id || current_user.admin?

    redirect_to feed_path, alert: 'That post is under review.'
  end

  def post_params
    params.require(:post).permit(:body, :photo, :link_url)
  end
end

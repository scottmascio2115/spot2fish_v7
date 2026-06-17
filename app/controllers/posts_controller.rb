# frozen_string_literal: true

# User-authored feed posts: create from the feed composer, view permalink, and
# delete your own.
class PostsController < ApplicationController
  before_action :set_post, only: %i[show destroy]
  before_action :block_suspended_poster, only: %i[create]

  def show; end

  def create
    @post = current_user.posts.build(post_params)
    if @post.save
      UnfurlLinkJob.perform_async(@post.id) if @post.link_provider == 'web'
      respond_with_shared_post
    else
      respond_with_invalid_post
    end
  end

  def destroy
    @post.destroy if @post.user == current_user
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
      format.turbo_stream { render :create, status: :unprocessable_entity }
      format.html { redirect_to feed_path, alert: @post.errors.full_messages.to_sentence }
    end
  end

  def set_post
    @post = Post.find(params[:id])
  end

  def post_params
    params.require(:post).permit(:body, :photo, :link_url)
  end
end

# frozen_string_literal: true

# Toggle recasts (the fishing-themed repost) on a Post. A recast resurfaces the
# post in the recaster's crew feed at the recast's own timestamp. Post-only for
# now, so no polymorphic type param (cf. LikesController).
class RecastsController < ApplicationController
  def create
    @post = find_post(params[:post_id])
    recast = current_user.recasts.find_or_create_by(post: @post)
    push_recast_notification if recast.previously_new_record?
    respond
  end

  def destroy
    recast = current_user.recasts.find(params[:id])
    @post = recast.post
    recast.destroy
    respond
  end

  private

  def find_post(id)
    post = Post.find(id)
    raise ActiveRecord::RecordNotFound if post.respond_to?(:viewable_by?) && !post.viewable_by?(current_user)
    # Same rules as likes: a reported post is hidden until an admin reviews it,
    # and a block in either direction bars interacting with the other's posts.
    raise ActiveRecord::RecordNotFound if post.under_review?
    raise ActiveRecord::RecordNotFound if Block.between?(current_user, post.user)

    post
  end

  def respond
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_back fallback_location: feed_path }
    end
  end

  def push_recast_notification
    owner = @post.user
    return if owner.nil? || owner == current_user

    PushNotifier.notify(owner,
                        title: 'New recast',
                        body: "#{current_user.name} recast your post",
                        url: post_path(@post))
  end
end

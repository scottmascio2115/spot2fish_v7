# frozen_string_literal: true

# Toggle likes on feed items. Likes are polymorphic over Post, Spot, Comment,
# Catch, and Trophy.
class LikesController < ApplicationController
  LIKEABLE_TYPES = %w[Post Spot Comment Catch Trophy].freeze

  def create
    @likeable = find_likeable(params[:likeable_type], params[:likeable_id])
    like = current_user.likes.find_or_create_by(likeable: @likeable)
    push_like_notification(like) if like.previously_new_record?
    respond
  end

  def destroy
    like = current_user.likes.find(params[:id])
    @likeable = like.likeable
    like.destroy
    respond
  end

  private

  def find_likeable(type, id)
    raise ActiveRecord::RecordNotFound unless LIKEABLE_TYPES.include?(type)

    record = type.constantize.find(id)
    raise ActiveRecord::RecordNotFound if record.respond_to?(:viewable_by?) && !record.viewable_by?(current_user)

    record
  end

  def respond
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_back fallback_location: feed_path }
    end
  end

  def push_like_notification(like)
    owner = like.likeable.try(:user)
    return if owner.nil? || owner == current_user

    PushNotifier.notify(owner,
                        title: 'New like',
                        body: "#{current_user.name} liked your #{like.likeable.model_name.human.downcase}",
                        url: likeable_path(like.likeable))
  end

  # App-relative deep-link target for the push. Comments aren't routable on
  # their own, so link to the thing they were left on.
  def likeable_path(likeable)
    routable = likeable.is_a?(Comment) ? likeable.commentable : likeable
    polymorphic_path(routable)
  end
end

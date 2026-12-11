# frozen_string_literal: true

# Toggle likes on feed items. Likes are polymorphic over Post, Spot, Comment,
# Catch, and Trophy.
class LikesController < ApplicationController
  LIKEABLE_TYPES = %w[Post Spot Comment Catch Trophy].freeze

  # Native tabs keep long-lived page snapshots, so like requests routinely
  # arrive for stale state (like already gone, likeable deleted or hidden).
  # A redirect here would land inside the like turbo-frame and paint
  # "Content missing" — respond with a turbo_stream instead.
  rescue_from ActiveRecord::RecordNotFound, with: :likeable_gone

  def create
    @likeable = find_likeable(params[:likeable_type], params[:likeable_id])
    like = current_user.likes.find_or_create_by(likeable: @likeable)
    push_like_notification(like) if like.previously_new_record?
    respond
  end

  def destroy
    like = current_user.likes.find_by(id: params[:id])
    # Like row already gone (double-tap, unliked elsewhere): fall back to the
    # likeable params the button carries and re-render the frame anyway.
    @likeable = like ? like.likeable : find_likeable(params[:likeable_type], params[:likeable_id])
    like&.destroy
    respond
  end

  private

  def find_likeable(type, id)
    raise ActiveRecord::RecordNotFound unless LIKEABLE_TYPES.include?(type)

    record = type.constantize.find(id)
    raise ActiveRecord::RecordNotFound if hidden_from_liker?(record) || blocked_from?(record)

    record
  end

  # Under review itself, not visible to this angler, or (a comment) left on
  # something that is under review.
  def hidden_from_liker?(record)
    return true if record.respond_to?(:under_review?) && record.under_review?
    return true if record.respond_to?(:viewable_by?) && !record.viewable_by?(current_user)

    parent_hidden_for_review?(record)
  end

  # A block in either direction bars liking the other angler's content, the
  # same as commenting on it: the blocked side must not be able to keep
  # pinging the blocker with "liked your post" pushes. (Unliking stays open.)
  def blocked_from?(record)
    owners_of(record).any? { |owner| Block.between?(current_user, owner) }
  end

  # A comment is hidden along with the post, spot or trophy it was left on
  # while that parent has a pending report: CommentsController closes the
  # thread to everyone but the parent's owner and admins, and liking follows
  # the same rule (no "liked your comment" push from a stale card either).
  def parent_hidden_for_review?(record)
    return false unless record.is_a?(Comment)

    parent = record.commentable
    return false unless parent.under_review?

    !(current_user.admin? || owners_of(parent).include?(current_user))
  end

  def owners_of(record)
    record.is_a?(Spot) ? record.users : [record.try(:user)]
  end

  def likeable_gone
    message = 'That content is no longer available.'
    respond_to do |format|
      format.turbo_stream do
        flash.now[:alert] = message
        streams = [turbo_stream.prepend('flash', partial: 'layouts/flash_messages')]
        streams << turbo_stream.remove(stale_card_dom_id) if stale_card_dom_id
        render turbo_stream: streams, status: :not_found
      end
      format.html { redirect_back fallback_location: feed_path, alert: message }
    end
  end

  # Card frame id for the vanished likeable (post_42, comment_7, …), derivable
  # from params alone. Whitelisted through LIKEABLE_TYPES so a crafted
  # likeable_type can't inject an arbitrary dom id. Nil for old cached forms
  # that predate the params — those get the flash-only response.
  def stale_card_dom_id
    type, id = params.values_at(:likeable_type, :likeable_id)
    "#{type.underscore}_#{id}" if LIKEABLE_TYPES.include?(type) && id.present?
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

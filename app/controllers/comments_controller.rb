# frozen_string_literal: true

# Comments on a commentable (Post or Spot): list (paginated for "load more"),
# create from the inline form, and delete your own (or, as the parent's owner,
# moderate others').
class CommentsController < ApplicationController
  PER_PAGE = 2

  before_action :block_suspended_poster, only: %i[create]
  before_action :set_commentable, only: %i[index create]

  def index
    @comments = @commentable.comments.not_under_review.visible_to(current_user).most_liked
                            .includes(:likes, :commentable, user: { avatar_attachment: :blob })
                            .page(params[:page]).per(PER_PAGE)
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to @commentable }
    end
  end

  def create
    return head :forbidden if blocked_from_commenting?

    @comment = @commentable.comments.build(comment_params)
    @comment.user = current_user
    @comment.save ? respond_with_comment : respond_with_invalid_comment
  end

  def destroy
    @comment = Comment.find(params[:id])
    @commentable = @comment.commentable
    return head :forbidden unless can_delete?(@comment)

    @comment.destroy
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to @commentable, notice: 'Comment deleted.' }
    end
  end

  private

  def respond_with_comment
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to @commentable, notice: 'Comment added.' }
    end
  end

  def respond_with_invalid_comment
    respond_to do |format|
      format.turbo_stream { render :create, status: :unprocessable_content }
      format.html { redirect_to @commentable, alert: @comment.errors.full_messages.to_sentence }
    end
  end

  def can_delete?(comment)
    comment.user == current_user || owner_of?(comment.commentable)
  end

  # The parent's owner may moderate comments on it.
  def owner_of?(commentable)
    case commentable
    when Post then commentable.user == current_user
    when Spot then commentable.owned_by?(current_user)
    else false
    end
  end

  # A block in either direction bars commenting on the other's content — the
  # blocked side must not be able to keep interacting with the blocker.
  def blocked_from_commenting?
    commentable_owners.any? { |owner| Block.between?(current_user, owner) }
  end

  def commentable_owners
    case @commentable
    when Post then [@commentable.user]
    when Spot then @commentable.users
    when Trophy then [@commentable.catch.user]
    else []
    end
  end

  def set_commentable
    @commentable = find_commentable
    raise ActiveRecord::RecordNotFound unless viewable_commentable?
    raise ActiveRecord::RecordNotFound if hidden_for_review?
  end

  # Reported content is hidden from everyone but its author and admins until
  # it has been reviewed (see the show actions of posts, spots and catches);
  # its comment thread follows the same rule, for reading and for posting.
  def hidden_for_review?
    return false unless @commentable.under_review?

    !(current_user.admin? || commentable_owners.include?(current_user))
  end

  def find_commentable
    if params[:post_id]
      Post.find(params[:post_id])
    elsif params[:spot_id]
      Spot.find(params[:spot_id]) # rubocop:disable Spot2fish/UnscopedParamsFinder -- set_commentable, the only caller, raises RecordNotFound unless viewable_commentable?
    elsif params[:trophy_id]
      Trophy.find(params[:trophy_id])
    else
      raise ActiveRecord::RecordNotFound
    end
  end

  # A private or shared spot's comment thread is only for the people who can
  # see the spot. Without this, any signed-in angler could read or post on it
  # by guessing the spot id. (Posts have no per-viewer privacy; a trophy
  # follows its winning catch.)
  def viewable_commentable?
    !@commentable.respond_to?(:viewable_by?) || @commentable.viewable_by?(current_user)
  end

  def comment_params
    params.require(:comment).permit(:body)
  end
end

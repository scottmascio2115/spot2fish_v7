# frozen_string_literal: true

module CommentsHelper
  # A comment can be deleted by its author or by the owner of the parent
  # commentable (Post author or Spot owner) for moderation.
  def can_delete_comment?(comment)
    return false unless current_user

    comment.user == current_user || comment_parent_owner?(comment.commentable)
  end

  def comment_parent_owner?(commentable)
    case commentable
    when Post then commentable.user == current_user
    when Spot then commentable.owned_by?(current_user)
    else false
    end
  end
end

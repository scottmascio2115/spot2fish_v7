# frozen_string_literal: true

# Comments on a post: list (paginated for "load more"), create from the inline
# form, and delete your own (or, as the post owner, moderate others').
class CommentsController < ApplicationController
  PER_PAGE = 2

  before_action :set_post, only: %i[index create]

  def index
    @comments = @post.comments.not_under_review.most_liked.page(params[:page]).per(PER_PAGE)
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to post_path(@post) }
    end
  end

  def create
    @comment = @post.comments.build(comment_params)
    @comment.user = current_user
    @comment.save ? respond_with_comment : respond_with_invalid_comment
  end

  def destroy
    @comment = Comment.find(params[:id])
    @post = @comment.post
    return head :forbidden unless can_delete?(@comment)

    @comment.destroy
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to post_path(@post), notice: 'Comment deleted.' }
    end
  end

  private

  def respond_with_comment
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to post_path(@post), notice: 'Comment added.' }
    end
  end

  def respond_with_invalid_comment
    respond_to do |format|
      format.turbo_stream { render :create, status: :unprocessable_entity }
      format.html { redirect_to post_path(@post), alert: @comment.errors.full_messages.to_sentence }
    end
  end

  def can_delete?(comment)
    comment.user == current_user || comment.post.user == current_user
  end

  def set_post
    @post = Post.find(params[:post_id])
  end

  def comment_params
    params.require(:comment).permit(:body)
  end
end

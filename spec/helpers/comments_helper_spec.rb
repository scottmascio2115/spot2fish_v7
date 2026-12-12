# frozen_string_literal: true

require 'rails_helper'

# Who is offered the delete control on a comment. CommentsController enforces
# the same rule on the request; this is the half that decides what is shown.
RSpec.describe CommentsHelper, type: :helper do
  let(:author) { create(:user) }
  let(:stranger) { create(:user) }

  # The view gets current_user from Devise; a bare helper spec has no such method.
  def as(user)
    helper.define_singleton_method(:current_user) { user }
  end

  describe '#can_delete_comment?' do
    let(:post_owner) { create(:user) }
    let(:comment) { create(:comment, user: author, commentable: create(:post, user: post_owner)) }

    it 'is false for a visitor who is not signed in' do
      as(nil)

      expect(helper.can_delete_comment?(comment)).to be(false)
    end

    it 'is true for the author, who does not own the post' do
      as(author)

      expect(helper.can_delete_comment?(comment)).to be(true)
    end

    it 'is true for the owner of the post, who did not write the comment' do
      as(post_owner)

      expect(helper.can_delete_comment?(comment)).to be(true)
    end

    it 'is false for anyone else' do
      as(stranger)

      expect(helper.can_delete_comment?(comment)).to be(false)
    end
  end

  describe '#comment_parent_owner?' do
    it 'is true only for the author of a post' do
      post = create(:post, user: author)

      as(author)
      expect(helper.comment_parent_owner?(post)).to be(true)
      as(stranger)
      expect(helper.comment_parent_owner?(post)).to be(false)
    end

    it 'is true only for an owner of a spot' do
      spot = create(:spot, :public, users: [author])

      as(author)
      expect(helper.comment_parent_owner?(spot)).to be(true)
      as(stranger)
      expect(helper.comment_parent_owner?(spot)).to be(false)
    end

    it 'is false for anything that is neither a post nor a spot' do
      as(author)

      expect(helper.comment_parent_owner?(create(:catch, user: author))).to be(false)
    end
  end
end

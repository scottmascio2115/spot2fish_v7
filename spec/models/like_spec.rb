# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Like, type: :model do
  it 'likes a post' do
    expect(build(:like)).to be_valid
  end

  it 'likes a spot (polymorphic)' do
    spot = create(:spot, :public)
    expect(build(:like, likeable: spot)).to be_valid
  end

  it 'likes a comment (polymorphic)' do
    comment = create(:comment)
    expect(build(:like, likeable: comment)).to be_valid
  end

  it 'prevents a user from liking the same comment twice' do
    comment = create(:comment)
    user = create(:user)
    create(:like, user: user, likeable: comment)
    expect(build(:like, user: user, likeable: comment)).not_to be_valid
  end

  it 'prevents a user from liking the same item twice' do
    post = create(:post)
    user = create(:user)
    create(:like, user: user, likeable: post)
    duplicate = build(:like, user: user, likeable: post)
    expect(duplicate).not_to be_valid
  end

  it 'allows different users to like the same item' do
    post = create(:post)
    create(:like, likeable: post)
    expect(build(:like, likeable: post)).to be_valid
  end
end

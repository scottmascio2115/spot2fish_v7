# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Recast, type: :model do
  it 'recasts a post' do
    expect(build(:recast)).to be_valid
  end

  it 'belongs to a user and a post' do
    recast = create(:recast)
    expect(recast.user).to be_a(User)
    expect(recast.post).to be_a(Post)
  end

  it 'prevents a user from recasting the same post twice' do
    post = create(:post)
    user = create(:user)
    create(:recast, user: user, post: post)
    expect(build(:recast, user: user, post: post)).not_to be_valid
  end

  it 'allows different users to recast the same post' do
    post = create(:post)
    create(:recast, post: post)
    expect(build(:recast, post: post)).to be_valid
  end

  it 'is destroyed when its post is destroyed' do
    recast = create(:recast)
    expect { recast.post.destroy }.to change(described_class, :count).by(-1)
  end
end

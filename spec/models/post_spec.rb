# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Post, type: :model do
  it 'is valid with a body' do
    expect(build(:post, body: 'Caught a big one')).to be_valid
  end

  it 'is valid with a photo and no body' do
    post = build(:post, body: nil)
    post.photo.attach(io: StringIO.new('img'), filename: 'catch.png', content_type: 'image/png')
    expect(post).to be_valid
  end

  it 'is invalid without a body or a photo' do
    post = build(:post, body: nil)
    expect(post).not_to be_valid
    expect(post.errors[:base]).to include('Post must have text or a photo')
  end

  describe '.ordered' do
    it 'returns newest posts first' do
      older = create(:post, created_at: 2.days.ago)
      newer = create(:post, created_at: 1.hour.ago)
      expect(Post.ordered).to eq([newer, older])
    end
  end

  it 'destroys dependent likes' do
    post = create(:post)
    create(:like, likeable: post)
    expect { post.destroy }.to change(Like, :count).by(-1)
  end
end

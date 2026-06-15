# frozen_string_literal: true

require 'rails_helper'

RSpec.describe User, 'following behaviour', type: :model do
  let(:user)  { create(:user) }
  let(:other) { create(:user) }

  describe '#follow' do
    it 'creates a one-way follow' do
      user.follow(other)

      expect(user.following).to include(other)
      expect(other.followers).to include(user)
      expect(other.following).not_to include(user)
    end

    it 'is idempotent' do
      user.follow(other)
      expect { user.follow(other) }.not_to change(Follow, :count)
    end

    it 'will not follow itself' do
      expect { user.follow(user) }.not_to change(Follow, :count)
    end
  end

  describe '#unfollow' do
    it 'removes the follow' do
      user.follow(other)
      user.unfollow(other)

      expect(user.following?(other)).to be(false)
    end

    it 'is a no-op when not following' do
      expect { user.unfollow(other) }.not_to raise_error
      expect(user.following?(other)).to be(false)
    end
  end

  describe 'follower/following collections' do
    it 'tracks followers and following independently' do
      a = create(:user)
      b = create(:user)
      a.follow(user)
      b.follow(user)
      user.follow(a)

      expect(user.followers).to contain_exactly(a, b)
      expect(user.following).to contain_exactly(a)
    end
  end

  describe 'dependent destroy' do
    it 'removes follow rows in both directions when a user is destroyed' do
      user.follow(other)
      other.follow(user)

      expect { user.destroy }.to change(Follow, :count).by(-2)
    end
  end
end

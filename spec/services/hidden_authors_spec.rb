# frozen_string_literal: true

require 'rails_helper'

# The set of authors one viewer's feed leaves out (S2F-137): either side of a
# block, plus smoke-test accounts other than the viewer. FeedSources applies
# it to every pool and scope; spec/services/feed_sources_spec.rb covers that.
RSpec.describe HiddenAuthors, type: :service do
  let(:viewer) { create(:user) }
  let(:friend) { create(:user) }
  let(:blocked) { create(:user) }
  let(:blocker) { create(:user) }
  let(:smoke) { create(:user, :smoke_test) }

  let!(:posts) { [viewer, friend, blocked, blocker, smoke].index_with { |user| create(:post, user: user) } }

  def hidden_for(user)
    described_class.new(user.reload)
  end

  describe '#exclude' do
    it 'leaves out both sides of a block and smoke accounts, and keeps the viewer and everyone else' do
      Block.create!(blocker: viewer, blocked: blocked)
      Block.create!(blocker: blocker, blocked: viewer)

      kept = hidden_for(viewer).exclude(Post.where(id: posts.values.map(&:id)))

      expect(kept).to contain_exactly(posts[viewer], posts[friend])
    end

    it 'is a no-op for a viewer with no blocks when no smoke account has content' do
      posts[smoke].destroy!

      kept = hidden_for(viewer).exclude(Post.all)

      expect(kept).to include(posts[viewer], posts[friend], posts[blocked], posts[blocker])
    end

    it "keeps a smoke-test viewer's own rows while still leaving out other smoke accounts" do
      other_smoke_post = create(:post, user: create(:user, :smoke_test))

      kept = hidden_for(smoke).exclude(Post.all)

      expect(kept).to include(posts[smoke], posts[friend])
      expect(kept).not_to include(other_smoke_post)
    end

    it "filters on a joined table's user_id when one is named" do
      Block.create!(blocker: blocker, blocked: viewer)
      recast_of_blocker = create(:recast, user: friend, post: posts[blocker])
      recast_of_friend = create(:recast, user: viewer, post: posts[friend])

      kept = hidden_for(viewer).exclude(Recast.joins(:post), :posts)

      expect(kept).to contain_exactly(recast_of_friend)
      expect(kept).not_to include(recast_of_blocker)
    end
  end

  describe '#exclude_owners' do
    it 'leaves out spots owned by either side of a block or a smoke account, and keeps the viewer\'s own' do
      Block.create!(blocker: viewer, blocked: blocked)
      Block.create!(blocker: blocker, blocked: viewer)
      spots = [viewer, friend, blocked, blocker, smoke].index_with { |user| create(:spot, users: [user]) }

      kept = hidden_for(viewer).exclude_owners(Spot.where(id: spots.values.map(&:id)))

      expect(kept).to contain_exactly(spots[viewer], spots[friend])
    end
  end
end

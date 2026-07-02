# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CommentPreload do
  let(:author) { create(:user) }
  let(:post) { create(:post, user: author) }
  let(:spot) { create(:spot, :public, users: [author]) }

  def preload(*commentables)
    described_class.new(commentables)
  end

  describe '#count_for' do
    it 'counts visible comments per commentable across types' do
      2.times { create(:comment, commentable: post) }
      create(:comment, :on_spot, commentable: spot)

      loaded = preload(post, spot)
      expect(loaded.count_for(post)).to eq(2)
      expect(loaded.count_for(spot)).to eq(1)
    end

    it 'excludes comments under review and returns 0 for uncommented cards' do
      reported = create(:comment, commentable: post)
      create(:report, reportable: reported, user: author)

      loaded = preload(post, spot)
      expect(loaded.count_for(post)).to eq(0)
      expect(loaded.count_for(spot)).to eq(0)
    end
  end

  describe '#comments_for' do
    it 'returns the top comments by likes, ties broken by newest first' do
      old_liked = create(:comment, commentable: post, body: 'old but liked', created_at: 2.days.ago)
      create(:like, likeable: old_liked, user: author)
      create(:comment, commentable: post, body: 'fresh')
      create(:comment, commentable: post, body: 'older unliked', created_at: 1.day.ago)

      comments = preload(post).comments_for(post)
      expect(comments.map(&:body)).to eq(['old but liked', 'fresh'])
    end

    it 'caps each card at PER_PAGE comments and exposes next_page for the rest' do
      3.times { |i| create(:comment, commentable: post, body: "comment #{i}") }

      comments = preload(post).comments_for(post)
      expect(comments.size).to eq(CommentsController::PER_PAGE)
      expect(comments.next_page).to eq(2)
    end

    it 'has no next page when everything fits' do
      create(:comment, commentable: post)

      expect(preload(post).comments_for(post).next_page).to be_nil
    end

    it 'keeps per-card comments separate across mixed commentable types' do
      create(:comment, commentable: post, body: 'on the post')
      create(:comment, :on_spot, commentable: spot, body: 'on the spot')

      loaded = preload(post, spot)
      expect(loaded.comments_for(post).map(&:body)).to eq(['on the post'])
      expect(loaded.comments_for(spot).map(&:body)).to eq(['on the spot'])
    end

    it 'runs a bounded number of queries for a whole page of cards' do
      posts = create_list(:post, 5, user: author)
      posts.each { |p| create(:comment, commentable: p) }

      loaded = preload(*posts, spot)
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name] == 'SCHEMA' }
      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
        (posts + [spot]).each do |card|
          loaded.count_for(card)
          loaded.comments_for(card).to_a
        end
      end

      # 2 count queries (one per type) + 2 ranking queries + 1 hydration + its
      # eager loads (likes, commentables per type, authors + avatars) — the
      # total scales with commentable *types*, never with cards.
      expect(queries).to be <= 10
    end
  end
end

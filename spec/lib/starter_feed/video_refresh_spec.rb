# frozen_string_literal: true

require 'rails_helper'

RSpec.describe StarterFeed::VideoRefresh do
  let!(:personas) { create_list(:user, 2, :official) }
  let!(:real_user) { create(:user) }

  def video(id)
    {
      'url' => "https://www.youtube.com/watch?v=vid#{id}",
      'title' => "Fishing Video #{id}",
      'channel' => 'Trusted Channel',
      'link_image_url' => "https://i.ytimg.com/vi/vid#{id}/hqdefault.jpg"
    }
  end

  def run(videos:, posts_per_user: 2)
    described_class.new(videos: videos, posts_per_user: posts_per_user).run
  end

  it 'replaces every persona post — including non-video ones — with fresh video posts' do
    text_post = create(:post, user: personas.first, body: 'Old tip', link_url: nil)
    old_video = create(:post, user: personas.last, link_url: 'https://youtu.be/stale')
    old_like = create(:like, user: personas.first, likeable: old_video)

    expect(run(videos: Array.new(4) { |i| video(i) })).to be(true)

    expect(Post.exists?(text_post.id)).to be(false)
    expect(Post.exists?(old_video.id)).to be(false)
    expect(Like.exists?(old_like.id)).to be(false) # engagement cascades with the replaced post
  end

  it 'creates the configured number of video posts per persona, titled after the video' do
    run(videos: Array.new(4) { |i| video(i) })

    personas.each do |persona|
      posts = persona.posts.reload
      expect(posts.size).to eq(2)
      posts.each do |post|
        expect(post.link_provider).to eq('youtube')
        expect(post.body).to eq(post.link_title)
        expect(post.link_title).to match(/\AFishing Video \d+\z/)
        expect(post.link_image_url).to be_present
        expect(post.created_at).to be_between(1.day.ago, Time.current)
      end
    end
    # every post embeds a distinct video
    expect(Post.distinct.pluck(:link_url).size).to eq(4)
  end

  it 'seeds 3–7 likes on each fresh post, from other personas only' do
    create_list(:user, 6, :official) # 8 personas total — enough distinct likers for the full range

    run(videos: Array.new(16) { |i| video(i) })

    Post.find_each do |post|
      likers = post.likes.map(&:user)
      expect(likers.size).to be_between(3, 7)
      expect(likers).to all(be_official)
      expect(likers).not_to include(post.user)
    end
    expect(Like.where(user: real_user)).to be_empty # never fabricate real-user activity
  end

  it 'caps seeded likes at the personas available to like honestly' do
    run(videos: Array.new(4) { |i| video(i) }) # only 2 personas — 1 possible liker per post

    Post.find_each do |post|
      likers = post.likes.map(&:user)
      expect(likers).to contain_exactly(personas.find { |persona| persona != post.user })
    end
  end

  it 'leaves other users’ posts alone' do
    kept = create(:post, user: real_user, body: 'My real catch')

    run(videos: Array.new(4) { |i| video(i) })

    expect(Post.exists?(kept.id)).to be(true)
  end

  context 'with the founder account (official, but a real person)' do
    let!(:founder) { create(:user, :founder) }

    it 'keeps the founder’s own posts and the comments on them' do
      own_post = create(:post, user: founder, body: 'Tight lines from the dock', link_url: nil)
      comment = create(:comment, commentable: own_post, user: real_user, body: 'Nice one!')

      expect(run(videos: Array.new(6) { |i| video(i) })).to be(true)

      expect(Post.exists?(own_post.id)).to be(true)
      expect(Comment.exists?(comment.id)).to be(true)
    end

    it 'does not post videos or seed likes as the founder' do
      expect(run(videos: Array.new(6) { |i| video(i) })).to be(true)

      expect(founder.posts.reload).to be_empty
      expect(Like.where(user: founder)).to be_empty
    end

    it 'does not count the founder toward the videos it needs' do
      expect(run(videos: Array.new(4) { |i| video(i) })).to be(true)
      expect(personas.sum { |persona| persona.posts.count }).to eq(4)
    end
  end

  it 'aborts without touching existing posts when the fetch comes back short' do
    existing = create(:post, user: personas.first, link_url: 'https://youtu.be/keepme')

    expect(run(videos: Array.new(3) { |i| video(i) })).to be(false) # needs 4

    expect(Post.exists?(existing.id)).to be(true)
    expect(Post.count).to eq(1)
  end

  it 'dedupes videos by URL before deciding it has enough' do
    dupes = Array.new(4) { video(1) }

    expect(run(videos: dupes)).to be(false)
  end
end

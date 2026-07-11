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
    create(:like, user: personas.first, likeable: old_video)

    expect(run(videos: Array.new(4) { |i| video(i) })).to be(true)

    expect(Post.exists?(text_post.id)).to be(false)
    expect(Post.exists?(old_video.id)).to be(false)
    expect(Like.count).to eq(0) # engagement cascades with the replaced post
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
    expect(Post.pluck(:link_url).uniq.size).to eq(4)
  end

  it 'leaves other users’ posts alone' do
    kept = create(:post, user: real_user, body: 'My real catch')

    run(videos: Array.new(4) { |i| video(i) })

    expect(Post.exists?(kept.id)).to be(true)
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

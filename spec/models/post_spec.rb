# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Post, type: :model do
  describe '.not_under_review' do
    it 'excludes posts with a pending report and re-includes them once dismissed' do
      clean = create(:post)
      reported = create(:post)
      report = create(:report, reportable: reported)

      expect(Post.not_under_review).to contain_exactly(clean)

      report.dismissed!
      expect(Post.not_under_review).to contain_exactly(clean, reported)
    end
  end

  describe '#under_review?' do
    it 'is true only while a pending report exists' do
      post = create(:post)
      expect(post).not_to be_under_review
      create(:report, reportable: post)
      expect(post.reload).to be_under_review
    end
  end

  it 'is valid with a body' do
    expect(build(:post, body: 'Caught a big one')).to be_valid
  end

  it 'is valid with a photo and no body' do
    post = build(:post, body: nil)
    post.photo.attach(io: StringIO.new('img'), filename: 'catch.png', content_type: 'image/png')
    expect(post).to be_valid
  end

  it 'is invalid without a body, a photo, or a link' do
    post = build(:post, body: nil)
    expect(post).not_to be_valid
    expect(post.errors[:base]).to include('Post must have text, a photo, or a link')
  end

  describe 'links' do
    it 'is valid with only a link and no body' do
      expect(build(:post, body: nil, link_url: 'https://example.com/article')).to be_valid
    end

    it 'rejects a non-http(s) link' do
      post = build(:post, link_url: 'javascript:alert(1)')
      expect(post).not_to be_valid
      expect(post.errors[:link_url]).to include('must be a valid http(s) URL')
    end

    it 'derives the youtube provider and an embed url on save' do
      post = create(:post, link_url: 'https://youtu.be/dQw4w9WgXcQ')
      expect(post.link_provider).to eq('youtube')
      expect(post.video_embed_url).to eq('https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ')
    end

    it 'classifies a blog link as a web card with no embed url' do
      post = create(:post, link_url: 'https://example.com/blog/post')
      expect(post.link_provider).to eq('web')
      expect(post.video_embed_url).to be_nil
    end

    it 'may take a preview only from a web link that is not a shared catch' do
      share = "https://spot2fish.com/c/#{CatchShare.token_for(create(:catch))}"

      expect(create(:post, link_url: 'https://example.com/blog/post')).to be_previewable_link
      expect(create(:post, link_url: share)).not_to be_previewable_link
      expect(create(:post, link_url: 'https://youtu.be/dQw4w9WgXcQ')).not_to be_previewable_link
      expect(create(:post, link_url: nil)).not_to be_previewable_link
    end
  end

  describe '.videos / .non_videos' do
    it 'splits posts by video provider, keeping NULL-provider text posts in non_videos' do
      text = create(:post, body: 'no link here')
      youtube = create(:post, link_url: 'https://youtu.be/dQw4w9WgXcQ')
      vimeo = create(:post, link_url: 'https://vimeo.com/123456')
      blog = create(:post, link_url: 'https://example.com/blog/post')

      expect(Post.videos).to contain_exactly(youtube, vimeo)
      expect(Post.non_videos).to contain_exactly(text, blog)
    end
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

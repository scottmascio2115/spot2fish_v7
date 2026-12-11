# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Recasts', type: :request do
  let(:user) { create(:user) }

  before { sign_in user }

  it 'recasts a post' do
    target = create(:post)
    expect do
      post recasts_path, params: { post_id: target.id }
    end.to change(target.recasts, :count).by(1)
  end

  it 'is idempotent — recasting twice keeps a single recast' do
    target = create(:post)
    2.times { post recasts_path, params: { post_id: target.id } }
    expect(target.recasts.count).to eq(1)
  end

  it 'un-recasts via the recast id' do
    recast = create(:recast, user: user)
    expect do
      delete recast_path(recast)
    end.to change(Recast, :count).by(-1)
  end

  it "does not let a user undo someone else's recast" do
    recast = create(:recast)
    expect do
      delete recast_path(recast)
    end.not_to change(Recast, :count)
  end

  # Same rule as likes: a reported post is hidden until an admin reviews it.
  it 'refuses to recast a post that is under review' do
    target = create(:post)
    create(:report, reportable: target)

    expect do
      post recasts_path, params: { post_id: target.id },
                         headers: { 'Accept' => 'text/vnd.turbo-stream.html, text/html' }
    end.not_to change(Recast, :count)
    expect(response).to have_http_status(:not_found)
  end

  it 'still lets you undo a recast of a post that was reported afterwards' do
    recast = create(:recast, user: user)
    create(:report, reportable: recast.post)

    expect { delete recast_path(recast) }.to change(Recast, :count).by(-1)
  end

  it 'requires authentication' do
    sign_out user
    target = create(:post)
    post recasts_path, params: { post_id: target.id }
    expect(response).to redirect_to(new_user_session_path)
  end

  describe 'push notifications' do
    before { allow(PushNotifier).to receive(:notify) }

    it 'notifies the post author when someone recasts their post' do
      target = create(:post)

      post recasts_path, params: { post_id: target.id }

      expect(PushNotifier).to have_received(:notify)
        .with(target.user, title: 'New recast', body: "#{user.name} recast your post", url: "/posts/#{target.id}")
    end

    it 'does not notify when recasting your own post' do
      target = create(:post, user: user)

      post recasts_path, params: { post_id: target.id }

      expect(PushNotifier).not_to have_received(:notify)
    end

    it 'notifies once even when the recast is submitted twice' do
      target = create(:post)

      2.times { post recasts_path, params: { post_id: target.id } }

      expect(PushNotifier).to have_received(:notify).once
    end
  end
end

# frozen_string_literal: true

require 'rails_helper'

# Rails mounts POST /rails/active_storage/direct_uploads for every app, with
# no authentication. Spot2Fish never uses direct uploads (photos and avatars
# go through ordinary form posts, where they are moderated), so the endpoint
# must not hand out blob records and signed upload URLs.
RSpec.describe 'Active Storage direct uploads', type: :request do
  let(:blob_params) do
    { blob: { filename: 'anything.png', byte_size: 3, content_type: 'image/png',
              checksum: Digest::MD5.base64digest('img') } }
  end

  it 'is closed to guests' do
    expect do
      post rails_direct_uploads_path, params: blob_params, as: :json
    end.not_to change(ActiveStorage::Blob, :count)
    expect(response).to have_http_status(:not_found)
    expect(response.body).not_to include('direct_upload')
  end

  it 'is closed to signed-in anglers too (nothing in the app uses it)' do
    sign_in create(:user)

    expect do
      post rails_direct_uploads_path, params: blob_params, as: :json
    end.not_to change(ActiveStorage::Blob, :count)
    expect(response).to have_http_status(:not_found)
  end

  it 'leaves ordinary form uploads working' do
    user = create(:user)
    sign_in user
    photo = Rack::Test::UploadedFile.new(StringIO.new('img'), 'image/png', original_filename: 'fish.png')

    expect do
      post posts_path, params: { post: { body: 'Nice one', photo: photo } }
    end.to change(ActiveStorage::Blob, :count).by(1)
    expect(user.posts.last.photo).to be_attached
  end
end

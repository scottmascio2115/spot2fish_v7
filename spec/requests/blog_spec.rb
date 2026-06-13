# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Blog posts', type: :request do
  let!(:published) do
    BlogPost.create!(title: 'Catching Redfish', content: 'How to catch reds.',
                     slug: 'catching-redfish', published_date: Date.yesterday)
  end
  let!(:unpublished) do
    BlogPost.create!(title: 'Future Secrets', content: 'Not yet.',
                     slug: 'future-secrets', published_date: Date.tomorrow)
  end

  describe 'GET /blog' do
    it 'lists only published posts' do
      get '/blog'

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Catching Redfish')
      expect(response.body).not_to include('Future Secrets')
    end
  end

  describe 'GET /blog/:slug' do
    it 'shows a published post' do
      get "/blog/#{published.slug}"

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Catching Redfish')
    end

    it 'redirects to spots when the slug is unknown' do
      get '/blog/does-not-exist'

      expect(response).to redirect_to(spots_path)
    end
  end
end

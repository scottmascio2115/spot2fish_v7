# frozen_string_literal: true

require 'rails_helper'

# The inline comment form and delete button answer with turbo streams that
# re-render one card's comment, count and form. These run under the prosopite
# guard with no allowlist entry: each stream is a fixed handful of queries
# however long the thread already is.
RSpec.describe 'Comment turbo streams', type: :request do
  let(:viewer) { create(:user) }
  let(:others) { create_list(:user, 3) }

  before { sign_in viewer }

  def thread_on(commentable)
    others.each { |user| create(:comment, commentable: commentable, user: user) }
  end

  commentables = {
    'a post' => -> { create(:post, user: create(:user)) },
    'a spot' => -> { create(:spot, :public, users: [create(:user)]) },
    'a trophy' => -> { create(:catch, :public, :with_photo, fish: create(:fish)).trophies.first }
  }

  commentables.each do |label, build|
    describe "on #{label}" do
      let(:commentable) { instance_exec(&build) }

      before { thread_on(commentable) }

      it 'adds a comment and refreshes the count' do
        expect do
          post polymorphic_path([commentable, :comments]),
               params: { comment: { body: 'Tight lines' } }, as: :turbo_stream
        end.to change(commentable.comments, :count).by(1)

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq('text/vnd.turbo-stream.html')
        expect(response.body).to include('Tight lines', '4 comments')
      end

      it 're-renders the form when the comment is invalid' do
        post polymorphic_path([commentable, :comments]),
             params: { comment: { body: '' } }, as: :turbo_stream

        expect(response).to have_http_status(:unprocessable_content)
      end

      it 'deletes your own comment and refreshes the count' do
        mine = create(:comment, commentable: commentable, user: viewer)

        delete polymorphic_path([commentable, mine]), as: :turbo_stream

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('3 comments')
        expect(Comment.exists?(mine.id)).to be(false)
      end

      it 'pages through the thread' do
        get polymorphic_path([commentable, :comments], page: 2), as: :turbo_stream

        expect(response).to have_http_status(:ok)
      end
    end
  end
end

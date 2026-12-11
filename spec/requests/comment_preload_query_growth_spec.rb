# frozen_string_literal: true

require 'rails_helper'

# Every comment row asks "may the viewer delete this?" (author, or owner of the
# parent post/spot). CommentPreload hands each comment the page's own card
# record, so that check reads the card's eager loads instead of querying once
# per comment — these specs pin that by doubling the cards on each list page.
RSpec.describe 'Comment threads on card lists: query growth', type: :request do
  let(:viewer) { create(:user) }
  let(:commenter) { create(:user) }

  before { sign_in viewer }

  def comment_on(record)
    2.times { create(:comment, commentable: record, user: commenter, body: 'Nice one') }
  end

  def expect_flat_and_doubled(grow, &request)
    small, large = expect_flat_query_count(grow: grow, &request)

    expect(small.scan('Nice one').size).to eq(6)
    expect(large.scan('Nice one').size).to eq(12)
  end

  it 'stays flat on the feed blend (spot + post cards from the crew)' do
    author = create(:user)
    viewer.follow(author)
    grow = lambda do
      comment_on(create(:spot, :public, users: [author]))
      2.times { comment_on(create(:post, user: author)) }
    end

    expect_flat_and_doubled(grow) { get feed_path(seed: 7) }
  end

  it "stays flat on the feed's My Spots tab" do
    grow = -> { 3.times { comment_on(create(:spot, users: [viewer])) } }

    expect_flat_and_doubled(grow) { get feed_path(type: 'my_spots') }
  end

  it "stays flat on the feed's Public Spots tab" do
    grow = -> { 3.times { comment_on(create(:spot, :public, users: [create(:user)])) } }

    expect_flat_and_doubled(grow) { get feed_path(type: 'public_spots') }
  end

  it "stays flat on the feed's Posts tab" do
    grow = lambda do
      3.times do
        author = create(:user)
        viewer.follow(author)
        comment_on(create(:post, user: author))
      end
    end

    expect_flat_and_doubled(grow) { get feed_path(type: 'posts') }
  end

  it 'stays flat on Discover' do
    official = create(:user, :official)
    grow = lambda do
      2.times { comment_on(create(:spot, :public, users: [create(:user)])) }
      comment_on(create(:post, user: official))
    end

    expect_flat_and_doubled(grow) { get discover_path }
  end

  it 'stays flat on the spots index' do
    grow = -> { 3.times { comment_on(create(:spot, users: [viewer])) } }

    expect_flat_and_doubled(grow) { get spots_path }
  end

  it "stays flat on the spots index's Public tab" do
    grow = -> { 3.times { comment_on(create(:spot, :public, users: [create(:user)])) } }

    expect_flat_and_doubled(grow) { get spots_path(tab: 'public') }
  end

  it 'stays flat on a profile timeline' do
    star = create(:user)
    grow = lambda do
      2.times { comment_on(create(:spot, :public, users: [star])) }
      comment_on(create(:post, user: star))
    end

    expect_flat_and_doubled(grow) { get profile_path(star) }
  end

  it "still offers Delete on others' comments to the parent's owner, and to nobody else" do
    mine = create(:spot, :public, users: [viewer], name: 'Viewer Pier')
    theirs = create(:spot, :public, users: [create(:user)], name: 'Stranger Pier')
    on_mine = create(:comment, commentable: mine, user: commenter)
    create(:comment, commentable: theirs, user: commenter)

    get spots_path
    expect(response.body).to include(spot_comment_path(mine, on_mine))

    get spots_path(tab: 'public')
    expect(response.body).to include('Stranger Pier')
    expect(response.body).not_to include('Delete comment')
  end
end

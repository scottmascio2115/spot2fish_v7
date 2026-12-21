# frozen_string_literal: true

require 'rails_helper'

# AnglerStats feeds the counts on angler cards (Discover, the Anglers
# directory). Counting a private spot or catch would leak that it exists, so
# only public spots and public catches may be counted.
RSpec.describe AnglerStats do
  it 'counts followers, following and only public spots and catches per user' do
    angler = create(:user)
    friend = create(:user)
    quiet = create(:user)
    outsider = create(:user)

    create(:follow, follower: friend, followed: angler)
    create(:follow, follower: outsider, followed: angler)
    create(:follow, follower: angler, followed: friend)
    create(:follow, follower: outsider, followed: friend)

    create_list(:spot, 2, :public, users: [angler])
    create(:spot, users: [angler]) # private
    create(:spot, :shared, users: [angler]) # shared, not public
    # Shared with the angler but owned by someone else: never theirs to count,
    # even when that spot is public.
    create(:spot_share, spot: create(:spot, :shared, users: [outsider]), user: angler)
    create(:spot_share, spot: create(:spot, :public, users: [outsider]), user: angler)

    create(:catch, :public, user: angler)
    create(:catch, user: angler) # private
    create(:catch, :public, user: friend)
    create_list(:catch, 2, :public, user: outsider)

    stats = described_class.for([angler, friend, quiet])

    expect(stats.keys).to eq(%i[followers following public_spots public_catches])
    expect(stats[:followers]).to eq(angler.id => 2, friend.id => 2)
    expect(stats[:following]).to eq(angler.id => 1, friend.id => 1)
    expect(stats[:public_spots]).to eq(angler.id => 2)
    expect(stats[:public_catches]).to eq(angler.id => 1, friend.id => 1)

    # Nothing at all: no key, which callers read as 0; outsiders never appear.
    stats.each_value do |counts|
      expect(counts).not_to have_key(quiet.id)
      expect(counts).not_to have_key(outsider.id)
    end
  end

  it 'counts a co-owned public spot once for each listed owner, and never a private co-owned one' do
    first = create(:user)
    second = create(:user)
    unlisted = create(:user)
    create(:spot, :public, users: [first, second])
    create(:spot, :public, users: [first, unlisted])
    create(:spot, users: [first, second]) # private, co-owned

    stats = described_class.for([first, second])

    expect(stats[:public_spots]).to eq(first.id => 2, second.id => 1)
    expect(stats[:public_spots]).not_to have_key(unlisted.id)
  end

  it 'returns four empty hashes for an empty list' do
    create(:follow)
    create(:catch, :public)

    expect(described_class.for([])).to eq(followers: {}, following: {}, public_spots: {}, public_catches: {})
  end
end

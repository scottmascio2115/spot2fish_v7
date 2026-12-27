# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Profiles', type: :request do
  let(:user)  { create(:user, email: 'me@example.com') }
  let(:other) { create(:user, email: 'angler@example.com') }

  before { sign_in user }

  describe 'GET /profiles' do
    it 'lists other anglers but not the current user' do
      other
      get profiles_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Angler')
      expect(response.body).not_to include('me@example.com')
    end

    it 'ranks a popular, complete angler above an empty ghost account' do
      star = create(:user, display_name: 'Star Angler', bio: 'Tournament pro.',
                           experience_level: 'Pro / Guide', fishing_styles: %w[Fly Bass])
      create(:user, display_name: 'Ghost Angler')
      create_list(:user, 5).each { |fan| fan.follow(star) }

      get profiles_path

      expect(response.body.index('Star Angler')).to be < response.body.index('Ghost Angler')
    end

    it 'shows rich detail and a guide badge for official anglers' do
      create(:user, :official, display_name: 'Captain Official',
                               bio: 'Your friendly neighborhood guide.',
                               favorite_species: 'Tarpon', home_water: 'Boca Grande')

      get profiles_path

      expect(response.body).to include('Spot2Fish Guide')
      expect(response.body).to include('Captain Official')
      expect(response.body).to include('Your friendly neighborhood guide.')
      expect(response.body).to include('Tarpon')
      expect(response.body).to include('catches')
      expect(response.body).to include('Angler since')
    end

    it 'does not badge ordinary anglers as guides' do
      create(:user, display_name: 'Regular Rick')

      get profiles_path

      expect(response.body).to include('Regular Rick')
      expect(response.body).not_to include('Spot2Fish Guide')
    end

    describe 'fuzzy name search' do
      it 'keeps anglers matching the query and drops the rest' do
        create(:user, display_name: 'Bass Master Bob')
        create(:user, display_name: 'Trout Tina')

        get profiles_path(q: 'bass')

        expect(response.body).to include('Bass Master Bob')
        expect(response.body).not_to include('Trout Tina')
      end

      it 'tolerates typos via subsequence matching' do
        create(:user, display_name: 'Marlin Mary')

        get profiles_path(q: 'mrln')

        expect(response.body).to include('Marlin Mary')
      end

      it 'shows a no-results message when nothing matches' do
        create(:user, display_name: 'Pike Pete')

        get profiles_path(q: 'zzzzz')

        expect(response.body).to include('No anglers match')
        expect(response.body).not_to include('Pike Pete')
      end
    end

    describe 'infinite scroll' do
      it 'serves the next page as a turbo stream (append + next sentinel)' do
        create_list(:user, 35)

        get profiles_path(page: 1), as: :turbo_stream

        expect(response.media_type).to eq('text/vnd.turbo-stream.html')
        expect(response.body).to include('action="append" target="anglers_items"')
        expect(response.body).to include('action="replace" target="profiles_pagination"')
        expect(response.body).to match(/data-infinite-scroll-url-value="[^"]*page=2/)
      end

      it 'carries the search query through to the next page' do
        create_list(:user, 35, display_name: 'Carp Captain')

        get profiles_path(page: 1, q: 'carp'), as: :turbo_stream

        expect(response.body).to match(/data-infinite-scroll-url-value="[^"]*q=carp/)
      end
    end
  end

  describe 'GET /profiles/:id' do
    it 'shows only the angler public spots' do
      create(:spot, :public, users: [other], name: 'Open Water')
      create(:spot, users: [other], name: 'Secret Hole')

      get profile_path(other)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Open Water')
      expect(response.body).not_to include('Secret Hole')
    end

    it 'hides reported posts and spots from the profile timeline' do
      create(:report, reportable: create(:post, user: other, body: 'Flagged update'), user: user)
      create(:post, user: other, body: 'Clean update')
      create(:report, reportable: create(:spot, :public, users: [other], name: 'Flagged Spot'), user: user)
      create(:spot, :public, users: [other], name: 'Clean Spot')

      get profile_path(other)

      expect(response.body).to include('Clean update')
      expect(response.body).to include('Clean Spot')
      expect(response.body).not_to include('Flagged update')
      expect(response.body).not_to include('Flagged Spot')
    end

    it 'shows a Follow button on another angler profile' do
      get profile_path(other)
      expect(response.body).to include("follow_#{other.id}")
    end

    it 'reflects an existing follow as Following' do
      user.follow(other)
      get profile_path(other)
      expect(response.body).to include("unfollow_#{other.id}")
    end

    it 'hides the follow button on your own profile' do
      get profile_path(user)
      expect(response.body).not_to include("follow_#{user.id}")
      expect(response.body).not_to include("unfollow_#{user.id}")
    end

    it 'badges an official account as a Spot2Fish Guide' do
      guide = create(:user, :official, display_name: 'Official Olivia')

      get profile_path(guide)
      expect(response.body).to include('Spot2Fish Guide')
    end

    describe 'content-type filter' do
      before do
        create(:post, user: other, body: 'PROFILE-POST')
        create(:spot, :public, users: [other], name: 'Profile Reef')
        create(:catch, :public, user: other, fish: create(:fish, name: 'Profile Snapper'))
        # A trophy-worthy catch on a private spot adds a trophy card (grouped with
        # catches) without leaking the spot name or adding a spot card.
        create(:catch, :public, :with_photo, user: other, fish: create(:fish, name: 'Profile Marlin'),
                                             spot: create(:spot, users: [other], name: 'Hidden Profile Cove'),
                                             length: 44, weight: nil)
      end

      it 'shows every content type by default' do
        get profile_path(other)

        expect(response.body).to include('PROFILE-POST')
        expect(response.body).to include('Profile Reef')
        expect(response.body).to include('Profile Snapper')
        expect(response.body).to include('earned a trophy')
      end

      it 'narrows to posts only' do
        get profile_path(other, type: 'posts')

        expect(response.body).to include('PROFILE-POST')
        expect(response.body).not_to include('Profile Reef')
        expect(response.body).not_to include('Profile Snapper')
        expect(response.body).not_to include('earned a trophy')
      end

      it 'narrows to spots only' do
        get profile_path(other, type: 'spots')

        expect(response.body).to include('Profile Reef')
        expect(response.body).not_to include('PROFILE-POST')
        expect(response.body).not_to include('Profile Snapper')
        expect(response.body).not_to include('earned a trophy')
      end

      it 'narrows to catches, including trophies' do
        get profile_path(other, type: 'catches')

        expect(response.body).to include('Profile Snapper')
        expect(response.body).to include('earned a trophy')
        expect(response.body).not_to include('PROFILE-POST')
        expect(response.body).not_to include('Profile Reef')
      end

      it 'falls back to the full timeline for an unknown type' do
        get profile_path(other, type: 'bogus')

        expect(response.body).to include('PROFILE-POST')
        expect(response.body).to include('Profile Reef')
        expect(response.body).to include('Profile Snapper')
      end

      it 'renders the four filter segments and marks the active one' do
        get profile_path(other, type: 'spots')

        %w[All Posts Spots Catches].each { |label| expect(response.body).to include(label) }
        active = response.body.scan(%r{<a[^>]*m3-segmented__segment--active[^>]*>.*?</a>}m).join
        expect(active).to include('Spots')
        expect(active).not_to include('Catches')
      end
    end
  end

  describe 'GET /profiles/:id and private catches' do
    before { sign_in user }

    def land(fish_name, public:)
      create(:catch, :with_photo, user: other, fish: create(:fish, name: fish_name), length: 44, weight: nil,
                                  public: public)
    end

    it "never shows an angler's private catch as a trophy" do
      land('Private Profile Gar', public: false)

      get profile_path(other)

      expect(response.body).not_to include('Private Profile Gar')
      expect(response.body).not_to include('earned a trophy')
    end

    it 'drops the trophy card once the catch is made private' do
      catch = land('Withdrawn Profile Gar', public: true)
      get profile_path(other, type: 'catches')
      expect(response.body).to include('earned a trophy')

      catch.update!(public: false)
      get profile_path(other, type: 'catches')

      expect(response.body).not_to include('Withdrawn Profile Gar')
      expect(response.body).not_to include('earned a trophy')
    end

    it 'hides a leftover trophy still attached to a private catch' do
      land('Leftover Profile Gar', public: true).update_column(:public, false)

      get profile_path(other)

      expect(response.body).not_to include('Leftover Profile Gar')
      expect(response.body).not_to include('earned a trophy')
    end
  end

  # S2F-152 (personal_bests): the PB chip on the angler's public personal
  # best in the profile timeline, worked out for the whole page at once.
  describe 'GET /profiles/:id personal bests' do
    include ActiveSupport::Testing::TimeHelpers

    let(:crappie) { create(:fish, name: 'Black Crappie') }

    around { |example| travel_to(Time.zone.local(2026, 12, 21, 12, 0, 0)) { example.run } }

    def land(length, angler: other, fish: crappie, public: true)
      create(:catch, user: angler, fish: fish, length: length, public: public, caught_at: 1.day.ago)
    end

    def chip_frame_ids
      response.parsed_body.css('[aria-label^="Personal best"]')
              .map { |chip| chip.ancestors('turbo-frame').first['id'] }
    end

    def flag_off!
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:personal_bests, anything).and_return(false)
    end

    it "profile timeline shows the PB chip on the angler's public personal best" do
      land(10)
      pb = land(15)
      land(30, public: false)

      %w[all catches].each do |type|
        get profile_path(other, type: type)

        expect(response).to have_http_status(:ok)
        expect(chip_frame_ids).to eq(["catch_#{pb.id}"])
        expect(response.body).not_to include('30.0 in')
      end
    end

    it 'profile timeline with many catches raises no N+1' do
      species = [crappie] + create_list(:fish, 4)
      species.product([10, 12]).each { |fish, length| land(length, fish: fish) }

      queries = sql_queries { get profile_path(other, type: 'catches') }

      expect(response).to have_http_status(:ok)
      expect(chip_frame_ids.size).to eq(5)
      expect(queries.grep(/ROW_NUMBER/).size).to eq(1)
    end

    it "a blocked angler's header-only profile runs no PB query" do
      land(10)
      land(15)
      user.block(other)

      queries = sql_queries { get profile_path(other) }

      expect(response).to have_http_status(:ok)
      expect(chip_frame_ids).to be_empty
      expect(queries.grep(/ROW_NUMBER/)).to be_empty
    end

    it 'with personal_bests off: no PB chip on the profile timeline' do
      flag_off!
      land(10)
      land(15)

      queries = sql_queries { get profile_path(other, type: 'catches') }

      expect(response.body).to include('Black Crappie')
      expect(chip_frame_ids).to be_empty
      expect(queries.grep(/ROW_NUMBER|NULLS LAST/)).to be_empty
    end
  end

  describe 'GET /profiles/:id/followers' do
    it 'lists the anglers following the user' do
      fan = create(:user, email: 'fan@example.com')
      fan.follow(other)

      get followers_profile_path(other)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Followers')
      expect(response.body).to include(profile_path(fan))
    end

    it 'shows an empty message when there are no followers' do
      get followers_profile_path(other)
      expect(response.body).to include('No followers yet.')
    end
  end

  describe 'GET /profiles/:id/following' do
    it 'lists the anglers the user follows' do
      other.follow(user)

      get following_profile_path(other)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Following')
      expect(response.body).to include(profile_path(user))
    end

    it 'shows an empty message when not following anyone' do
      get following_profile_path(other)
      expect(response.body).to include('Not following anyone yet.')
    end
  end

  # S2F-151: the species list is the owner's logbook only.
  describe 'GET /profiles/:id and Your species' do
    it 'profile of another angler has no Your species section' do
      fish = create(:fish, name: 'Profile Pike')
      create(:catch, user: other, fish: fish, length: 30, public: true)
      create(:catch, user: other, fish: fish, length: 20, public: true)

      get profile_path(other, type: 'catches')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Profile Pike')
      expect(response.body).not_to include('Your species')
      expect(response.body).not_to include('your_species')
    end

    it 'own profile has no Your species section' do
      create(:catch, user: user, fish: create(:fish, name: 'Own Profile Pike'), length: 30, public: true)

      get profile_path(user, type: 'catches')

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('your_species')
    end
  end
end

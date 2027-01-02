# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Mark Spot and bite mode', type: :request do
  let(:user) { create(:user) }
  let(:here) { { lat: '26.71234', long: '-82.29876' } }
  let(:page) { response.parsed_body }

  before { sign_in user }

  def mark(**extra)
    post quick_spots_path, params: here.merge(extra)
  end

  def turn_off(flag)
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(flag, user).and_return(false)
  end

  def bite_links(spot) = page.css("a[href='#{bite_catches_path(spot_id: spot.id)}']").map { |a| a.text.squish }

  def snackbars = page.css('.m3-snackbar').map { |bar| bar.text.squish }

  describe 'a spot just marked' do
    it 'offers bite mode there, beside the name field' do
      mark
      follow_redirect!

      expect(bite_links(user.spots.last)).to include(a_string_ending_with('Fish on? Start bite mode'))
      expect(response.body).to include('Spot marked!')
    end

    it 'shows one message, not the signal behind the card' do
      mark
      follow_redirect!

      expect(snackbars).to eq(['Spot marked — give it a name below.'])
    end

    it 'offers it on that landing only' do
      mark
      follow_redirect!
      get spot_path(user.spots.last)

      expect(response.body).not_to include('Fish on?')
    end

    it 'keeps the name field alone with the flag off' do
      turn_off(:mark_spot_bite_mode)
      mark
      follow_redirect!

      expect(response.body).to include('Spot marked!')
      expect(response.body).not_to include('Fish on?')
    end
  end

  describe 'close to a spot the angler already has' do
    let!(:saved) { create(:spot, users: [user], name: 'Old Pier', lat: 26.7125, long: -82.2988) }

    it 'saves nothing and offers bite mode at the saved spot, with no position in the address' do
      expect { mark }.not_to change(Spot, :count)

      expect(response).to redirect_to(spot_path(saved))
      follow_redirect!
      expect(page.at_css('#marked_near').text).to include('You already saved a spot here: Old Pier')
      expect(bite_links(saved)).to include(a_string_ending_with('Start bite mode'))
      expect(response.body).not_to include('Spot marked!')
      expect(snackbars).to be_empty
    end

    it 'marks a new spot at the same position when the angler asks for one' do
      mark
      follow_redirect!
      form = page.at_css("#marked_near form[action='#{quick_spots_path}']")
      fields = form.css('input[name]').to_h { |input| [input['name'], input['value']] }

      expect { post quick_spots_path, params: fields }.to change(user.spots, :count).by(1)
      added = user.spots.order(:id).last
      expect(added).to have_attributes(lat: 26.71234, long: -82.29876, visibility: 'private_spot')
      expect(response).to redirect_to(spot_path(added))
    end

    it 'marks a new spot, as before, with the flag off' do
      turn_off(:mark_spot_bite_mode)

      expect { mark }.to change(user.spots, :count).by(1)
      expect(response).to redirect_to(spot_path(user.spots.order(:id).last))
    end

    # The redirect can fail on a weak signal, leaving the flash for the next
    # spot page opened.
    it 'never offers a different spot when the redirect was lost' do
      other = create(:spot, users: [user], name: 'Far Cove', lat: 27.9, long: -82.9)
      mark
      get spot_path(other)

      expect(page.at_css('#marked_near')).to be_nil
      expect(bite_links(other)).to contain_exactly(a_string_ending_with('Bite mode'))
    end

    it 'keeps the offer out of the page Turbo shows again on Back, where the position would be old' do
      mark
      follow_redirect!

      expect(page.at_css('#marked_near')['data-turbo-temporary']).not_to be_nil
    end

    it 'says nothing on an ordinary visit to the saved spot' do
      get spot_path(saved)

      expect(page.at_css('#marked_near')).to be_nil
    end
  end

  it "marks a new spot next to another angler's public one, without a word about it" do
    create(:spot, users: [create(:user)], name: 'Not Yours', visibility: :public_spot, lat: 26.71234, long: -82.29876)

    expect { mark }.to change(user.spots, :count).by(1)
    follow_redirect!
    expect(response.body).not_to include('Not Yours')
  end
end

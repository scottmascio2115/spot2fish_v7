# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ApplicationHelper, type: :helper do
  describe '#flash_css_class' do
    it 'returns the correct class for notice' do
      expect(flash_css_class('notice')).to eq('success')
    end

    it 'returns the correct class for alert' do
      expect(flash_css_class('alert')).to eq('error')
    end

    it 'returns the correct class for warning' do
      expect(flash_css_class('warning')).to eq('warning')
    end

    it 'returns the default class for unknown types' do
      expect(flash_css_class('unknown')).to eq('info')
    end
  end

  describe '#flash_messages' do
    it 'keeps the words for the angler and drops the signals between actions' do
      words = { 'notice' => 'Saved.', 'alert' => 'No.', 'error' => 'Oops.', 'warning' => 'Careful.' }
      words.merge('quick_marked' => true, 'first_create' => 'spot', 'marked_near' => { 'lat' => '26.7' })
           .each { |key, value| helper.flash[key] = value }

      expect(helper.flash_messages).to eq(words)
    end
  end

  describe '#show_mark_spot_fab?' do
    before do
      without_partial_double_verification do
        allow(helper).to receive_messages(user_signed_in?: true, current_user: build_stubbed(:user))
      end
    end

    it 'shows the button to a signed-in angler' do
      expect(helper.show_mark_spot_fab?).to be(true)
    end

    it 'leaves it out on a page that asks for that' do
      helper.content_for(:no_mark_spot_fab, 'true')

      expect(helper.show_mark_spot_fab?).to be(false)
    end
  end

  describe '#avatar_tag' do
    it 'renders a silhouette placeholder when the user has no avatar' do
      html = helper.avatar_tag(build_stubbed(:user, display_name: 'Reel Deal'))

      expect(html).to include('m3-avatar--placeholder')
      expect(html).to include('title="Reel Deal"')
      expect(html).to include('person') # the m3-icon glyph
    end
  end

  describe '#guide_badge' do
    it 'badges an official account as a Spot2Fish Guide' do
      expect(helper.guide_badge(build_stubbed(:user, official: true)))
        .to include('Spot2Fish Guide')
    end

    it 'renders nothing for an ordinary angler' do
      expect(helper.guide_badge(build_stubbed(:user, official: false))).to be_nil
    end

    it 'defers to the founder badge for the founder' do
      expect(helper.guide_badge(build_stubbed(:user, founder: true, official: true))).to be_nil
    end
  end

  describe '#founder_badge' do
    it 'badges the founder account' do
      expect(helper.founder_badge(build_stubbed(:user, founder: true)))
        .to include('Founder')
    end

    it 'renders nothing for a non-founder' do
      expect(helper.founder_badge(build_stubbed(:user, founder: false))).to be_nil
    end
  end
end

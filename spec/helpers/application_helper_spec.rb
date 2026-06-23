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

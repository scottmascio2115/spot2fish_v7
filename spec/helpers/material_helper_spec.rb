# frozen_string_literal: true

require 'rails_helper'

RSpec.describe MaterialHelper, type: :helper do
  describe '#m3_icon' do
    it 'renders a decorative material-symbols span' do
      html = helper.m3_icon('anchor')

      expect(html).to have_css('span.material-symbols-outlined[aria-hidden="true"]', text: 'anchor')
    end

    it 'appends a custom css class' do
      html = helper.m3_icon('anchor', css: 'm3-app-bar__logo')

      expect(html).to have_css('span.material-symbols-outlined.m3-app-bar__logo')
    end
  end

  describe '#m3_link' do
    it 'renders an outlined button-styled link by default' do
      html = helper.m3_link('Save', '/spots')

      expect(html).to have_css('a.m3-btn.m3-btn--outlined[href="/spots"]', text: 'Save')
    end

    it 'honors the variant and merges extra classes and html options' do
      html = helper.m3_link('Go', '/x', variant: :filled, class: 'extra', id: 'go-link')

      expect(html).to have_css('a.m3-btn.m3-btn--filled.extra#go-link[href="/x"]')
    end

    it 'prepends an icon when one is given' do
      html = helper.m3_link('Map', '/m', icon: 'map')

      expect(html).to have_css('a.m3-btn span.material-symbols-outlined', text: 'map')
      expect(html).to have_link(href: '/m', text: 'map Map')
    end
  end
end

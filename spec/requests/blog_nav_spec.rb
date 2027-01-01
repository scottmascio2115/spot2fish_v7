# frozen_string_literal: true

require 'rails_helper'

# The engineering blog's readers are mostly not anglers (Scott, 2026-12-27), so
# every nav bar names it in full instead of leaving it to the footer.
RSpec.describe 'Engineering Blog in the nav bar', type: :request do
  def blog_links(nav)
    response.parsed_body.css("#{nav} a[href='#{blog_path}']").map { |link| link.at_css('span:last-child') || link }
            .map { |label| label.text.strip }
  end

  it 'is in the top bar of the home page' do
    get root_path
    expect(blog_links('.m3-landing-topbar nav')).to eq(['Engineering Blog'])
  end

  it 'is in the top bar of the public pages' do
    get faq_path
    expect(blog_links('.m3-public-nav')).to eq(['Engineering Blog'])
  end

  it 'is in the app bar and the phone drawer for a signed-in angler' do
    sign_in create(:user)
    get spots_path
    expect(blog_links('.m3-app-bar__nav')).to eq(['Engineering Blog'])
    expect(blog_links('.m3-nav-drawer__nav')).to eq(['Engineering Blog'])
  end
end

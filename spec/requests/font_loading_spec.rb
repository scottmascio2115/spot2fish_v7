# frozen_string_literal: true

require 'rails_helper'

# The Material Symbols stylesheet must be render-blocking with display=block on
# every layout: icon ligatures ("menu", "favorite") must never flash as visible
# text while the font loads. Roboto is body text, so the web layout may load it
# async with display=swap (visible fallback text is right there).
RSpec.describe 'Font loading strategy', type: :request do
  shared_examples 'blocking Material Symbols with display=block' do
    it 'links Material Symbols as a render-blocking stylesheet with display=block' do
      expect(response.body).to match(
        %r{<link rel="stylesheet" href="https://fonts\.googleapis\.com/css2\?family=Material\+Symbols\+Outlined[^"]*&amp;display=block">}
      )
    end

    it 'never loads Material Symbols via preload or display=swap' do
      expect(response.body).not_to match(/Material\+Symbols[^"]*display=swap/)
      expect(response.body).not_to match(/rel="preload"[^>]*Material\+Symbols/)
    end
  end

  describe 'web layout' do
    before { get root_path }

    it_behaves_like 'blocking Material Symbols with display=block'

    it 'loads Roboto async with display=swap' do
      expect(response.body).to match(
        %r{<link rel="preload" as="style" href="https://fonts\.googleapis\.com/css2\?family=Roboto:wght@400;500;700&amp;display=swap"}
      )
    end
  end

  describe 'app variant layout' do
    before do
      sign_in create(:user)
      get feed_path, headers: { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }
    end

    it_behaves_like 'blocking Material Symbols with display=block'

    it 'loads Roboto render-blocking (no preload swap in the webview)' do
      expect(response.body).to match(
        %r{<link rel="stylesheet" href="https://fonts\.googleapis\.com/css2\?family=Roboto:wght@400;500;700&amp;display=swap">}
      )
      expect(response.body).not_to include('rel="preload" as="style"')
    end
  end

  describe 'admin layout' do
    before do
      sign_in create(:user, :admin)
      get admin_root_path
    end

    it_behaves_like 'blocking Material Symbols with display=block'
  end
end

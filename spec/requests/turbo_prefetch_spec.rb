# frozen_string_literal: true

require 'rails_helper'

# Turbo 8 prefetches hovered links unless the page opts out. The opt-out lives
# in layouts/_turbo_meta, which every layout has to render: a layout that
# forgets it silently turns prefetch back on for all of its pages.
RSpec.describe 'Turbo prefetch opt-out', type: :request do
  let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }
  let(:opt_out) { '<meta name="turbo-prefetch" content="false">' }

  def layout_files
    Rails.root.glob('app/views/layouts/*.html*.erb').reject do |file|
      file.basename.to_s.start_with?('_') || file.basename.to_s.start_with?('mailer')
    end
  end

  it 'is rendered by every HTML layout, directly or through its meta partial' do
    partials = { '_meta' => Rails.root.join('app/views/layouts/_meta.html.erb').read,
                 '_meta_app' => Rails.root.join('app/views/layouts/_meta_app.html.erb').read }

    expect(layout_files.map { |file| file.basename.to_s })
      .to match_array(%w[admin.html.erb application.html+app.erb application.html.erb home.html.erb
                         public.html+app.erb public.html.erb])
    layout_files.each do |file|
      source = file.read
      partials.each { |name, body| source += body if source.include?(%(render "layouts/#{name.delete_prefix('_')}")) }
      expect(source).to include('render "layouts/turbo_meta"'), "#{file.basename} does not render layouts/turbo_meta"
    end
  end

  it 'is on the marketing landing page (home layout)' do
    get root_path
    expect(response.body).to include(opt_out)
  end

  it 'is on public SEO pages (public layout), on the web and in the app' do
    get faq_path
    expect(response.body).to include(opt_out)

    get faq_path, headers: { 'User-Agent' => native_ua }
    expect(response.body).to include('hotwire-native').and include(opt_out)
  end

  context 'when signed in' do
    before { sign_in create(:user) }

    it 'is on signed-in pages (application layout), on the web and in the app' do
      get spots_path
      expect(response.body).to include(opt_out)

      get spots_path, headers: { 'User-Agent' => native_ua }
      expect(response.body).to include('hotwire-native').and include(opt_out)
    end
  end

  it 'is on admin pages (admin layout)' do
    sign_in create(:user, admin: true)
    get admin_reports_path
    expect(response.body).to include(opt_out)
  end

  # Not opted into, so none of Turbo 8's other new page-level behaviours apply:
  # refreshes replace the body (no morphing) and navigations do not animate.
  it 'does not opt in to morphing refreshes or view transitions' do
    sign_in create(:user)
    get spots_path
    expect(response.body).not_to match(/turbo-refresh-method|turbo-refresh-scroll|view-transition/)
  end
end

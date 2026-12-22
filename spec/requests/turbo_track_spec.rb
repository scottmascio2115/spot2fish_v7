# frozen_string_literal: true

require 'rails_helper'

# Turbo compares the head elements marked data-turbo-track="reload" on every
# visit. When the set on the page it fetched differs from the set on the page
# it is leaving, it throws the fetched page away and reloads it in full: a
# second request for the same URL. A redirect's flash is consumed by the first
# request, so the reloaded page shows none (S2F-136: "Signed out successfully."
# and the account-deletion notice vanished on the landing page). Every web
# layout therefore tracks the same assets.
RSpec.describe 'Turbo-tracked head assets', type: :request do
  def tracked_assets
    response.parsed_body.css('head [data-turbo-track="reload"]')
            .map { |node| node['src'] || node['href'] }.sort
  end

  def tracked_on(path)
    get path
    expect(response).to have_http_status(:ok), "GET #{path} answered #{response.status}"
    tracked_assets
  end

  it 'tracks the same assets on application, home, public and admin layouts' do
    landing = tracked_on(root_path)
    # /discover needs a sign-in and renders the application layout, so the
    # signed-out public-layout page compared here is the FAQ.
    public_page = tracked_on(faq_path)

    angler = create(:user, agreed_to_terms: true)
    sign_in angler
    feed = tracked_on(feed_path)
    account = tracked_on(edit_user_registration_path)
    sign_out angler

    sign_in create(:user, admin: true, agreed_to_terms: true)
    admin = tracked_on(admin_root_path)

    expect(landing).not_to be_empty
    expect({ feed:, account:, public_page:, admin: })
      .to eq(feed: landing, account: landing, public_page: landing, admin: landing)
  end

  # QA (S2F-136): the rule holds beyond the one page per layout above, on the
  # other pages a redirect to / starts from or passes through: the sign-in and
  # terms pages, the unsubscribe form, the public catalogue pages, and the
  # signed-in pages that add the (untracked) Google Maps script.
  it 'tracks the landing page set on every other web page a visitor or angler moves between' do
    landing = tracked_on(root_path)
    signed_out = [new_user_session_path, terms_and_conditions_path, email_enroll_path, blog_path,
                  fish_index_path, public_spots_path, fishing_spot_finder_path]
    tracked = signed_out.index_with { |path| tracked_on(path) }

    sign_in create(:user, agreed_to_terms: true)
    [spots_path, feed_path(type: 'public_spots'), catches_path, faq_path].each do |path|
      tracked[path] = tracked_on(path)
    end

    expect(landing).not_to be_empty
    expect(tracked).to eq(tracked.keys.index_with { landing })
  end

  # S2F-170: the tag appears with the signal, so Turbo reloads once when the
  # signal changes (dropping an analytics script loaded before it) and never
  # between two pages that agree. Every layout must therefore render the same.
  it 'tracks the privacy signal the same way on every layout' do
    native = { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }
    tag = '<meta name="privacy-signal" content="on" data-turbo-track="reload">'
    angler = create(:user, agreed_to_terms: true)
    admin = create(:user, admin: true, agreed_to_terms: true)

    { {} => [], { 'DNT' => '0', 'Sec-GPC' => '0' } => [],
      { 'DNT' => '1' } => [tag], { 'Sec-GPC' => '1' } => [tag] }.each do |signal, expected|
      [[nil, root_path, {}], [nil, faq_path, {}], [nil, faq_path, native],
       [angler, spots_path, {}], [angler, spots_path, native], [admin, admin_root_path, {}]].each do |user, path, agent|
        user ? sign_in(user) : sign_out(:user)
        get path, headers: signal.merge(agent)

        expect(response).to have_http_status(:ok)
        tags = response.parsed_body.css('head meta[name="privacy-signal"]').map(&:to_html)
        expect(tags).to eq(expected), "#{path} with #{signal} #{agent}: #{tags}"
      end
    end
  end

  it 'loads the tour runtime on the feed untracked and without defer, ahead of the application bundle' do
    sign_in create(:user, agreed_to_terms: true)
    get feed_path

    scripts = response.parsed_body.css('head script[src]')
    abraham = scripts.index { |script| script['src'].match?(%r{/abraham(-[0-9a-f]+)?(\.digested)?\.js}) }
    application = scripts.index { |script| script['src'].match?(%r{/application(-[0-9a-f]+)?(\.digested)?\.js}) }

    expect(abraham).not_to be_nil, 'the feed head has no abraham script'
    expect(application).not_to be_nil, 'the feed head has no application script'
    expect(scripts[abraham].attributes.keys).not_to include('defer', 'async', 'data-turbo-track')
    expect(scripts[application]['defer']).not_to be_nil
    expect(abraham).to be < application
  end

  it 'keeps the sign-out notice for the landing page' do
    sign_in create(:user, agreed_to_terms: true)

    delete destroy_user_session_path

    expect(response).to redirect_to(root_path)
    expect(flash[:notice]).to eq('Signed out successfully.')
  end
end

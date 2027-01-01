# frozen_string_literal: true

require 'rails_helper'

# S2F-201 (flag offline_catch_queue): what the pages give the phone's queue of
# waiting catches, and that bite mode is today's page without the flag. The
# queue itself is app/javascript/offline_queue (Vitest).
RSpec.describe 'Offline catch queue', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:native) { { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' } }
  let(:turbo) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
  let(:user) { create(:user) }
  let(:spot) { create(:spot, users: [user], name: 'Dawn Cove', lat: 27.123456, long: -82.654321) }
  let(:bass) { Fish.find_or_create_by!(name: 'Largemouth Bass') }
  let(:start) { Time.zone.local(2026, 6, 1, 6, 0, 0) }
  let(:uuid) { '0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11' }

  around { |example| travel_to(start) { example.run } }

  def flag_off!
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:offline_catch_queue, anything).and_return(false)
  end

  def page = response.parsed_body

  def root = page.at_css('.m3-bite-mode')

  def angler_ids = page.css('head meta[name="angler-id"]').pluck('content')

  def stream_tally = Nokogiri::HTML5.fragment(response.body).at_css('turbo-stream template #bite_tally')

  def log_bass
    post bite_catches_path, params: { spot_id: spot.id, since: start.to_i, fish_id: bass.id }, headers: turbo
  end

  def undo_last = delete(bite_last_catches_path, params: { spot_id: spot.id, since: start.to_i }, headers: turbo)

  describe 'the bite page' do
    before { sign_in user }

    it 'starts the queue with the session and says what it does before any tap' do
      get bite_catches_path(spot_id: spot.id, bait: 'Spinnerbait')

      hint = 'Keep this page open. If the signal drops, your taps are saved on this phone. You need signal to open it.'
      expect(root.to_h).to include('data-controller' => 'offline-bite catch-zone',
                                   'data-offline-bite-spot-value' => spot.id.to_s,
                                   'data-offline-bite-since-value' => start.to_i.to_s,
                                   'data-offline-bite-bait-value' => 'Spinnerbait',
                                   'data-offline-bite-hint-value' => hint)
      expect(root['data-action']).to include('submit->offline-bite#submit')
      waiting = root.at_css('.m3-bite-mode__waiting[data-offline-bite-target="status"]')
      expect(waiting.text.strip).to eq(hint)
      expect(waiting['role']).to eq('status')
      expect(waiting.ancestors('#bite_tally')).to be_empty
    end

    it 'gives the phone nothing about where the spot is' do
      get bite_catches_path(spot_id: spot.id)

      expect(response.body).not_to include('27.12')
      expect(response.body).not_to include('-82.65')
      expect(root.to_h.values.join(' ')).not_to include('Dawn Cove')
    end

    it 'always shows Undo last, disabled until the session has a catch' do
      get bite_catches_path(spot_id: spot.id)
      expect(page.at_css('.m3-bite-mode__undo').to_h).to include('disabled', 'data-saved' => '')

      log_bass
      expect(stream_tally.at_css('.m3-bite-mode__undo')['disabled']).to be_nil
      expect(stream_tally.at_css('.m3-bite-mode__undo')['data-saved']).to eq('2026-06-01T06:00:00.000Z')

      undo_last
      expect(stream_tally.at_css('.m3-bite-mode__undo').to_h).to include('disabled', 'data-saved' => '')
    end

    it 'Undo last says when the catch it would remove was caught, as the phone writes a time' do
      create(:catch, user:, spot:, fish: bass, caught_at: Time.utc(2026, 6, 1, 5, 59, 30.25r))
      get bite_catches_path(spot_id: spot.id, since: start.to_i)

      expect(page.at_css('.m3-bite-mode__undo')['data-saved']).to eq('2026-06-01T05:59:30.250Z')
    end

    it 'keeps the room for the "Logged" line whether or not there is one' do
      get bite_catches_path(spot_id: spot.id)
      expect(page.at_css('#bite_tally .m3-bite-mode__line').text.strip).to eq('')

      log_bass
      line = stream_tally.at_css('.m3-bite-mode__line .m3-bite-mode__last-action')
      expect(line.text).to eq('Logged Largemouth Bass.')
    end

    describe 'the counts, when there are more than fit' do
      let(:whole) do
        '1 Greater Amberjack, 1 Largemouth Bass, 1 Lingcod, 1 Smallmouth Bass, 1 Spotted Seatrout this session'
      end

      before do
        ['Greater Amberjack', 'Largemouth Bass', 'Lingcod', 'Smallmouth Bass', 'Spotted Seatrout'].each do |name|
          create(:catch, user:, spot:, fish: Fish.find_or_create_by!(name:))
        end
      end

      it 'show the total and how many more, and keep every species for screen readers' do
        [{}, native].each do |headers|
          get(bite_catches_path(spot_id: spot.id, since: start.to_i), headers:)

          summary = page.at_css('#bite_tally .m3-bite-mode__summary[role="status"]')
          expect(summary.at_css('.visually-hidden').text).to eq(whole)
          expect(summary.css('[aria-hidden="true"]').map(&:text))
            .to eq(['5 fish: 1 Greater Amberjack, 1 Largemouth Bass, +3 more'])
        end
      end

      it 'leave room for the two lines about a spot from the "Want to try" list' do
        spot.update!(want_to_try: true)
        travel 5.seconds # not a double tap
        log_bass

        expect(stream_tally.at_css('.m3-bite-mode__line').text.strip)
          .to eq('Logged Largemouth Bass. First catch at a spot from your list!')
        expect(stream_tally.at_css('[aria-hidden="true"]').text).to eq('6 fish: 2 Largemouth Bass, +4 more')
      end

      it 'flag off lists them all, once' do
        flag_off!
        get bite_catches_path(spot_id: spot.id, since: start.to_i)

        summary = page.at_css('#bite_tally .m3-bite-mode__summary')
        expect(summary.inner_html).to eq(whole)
      end
    end

    it 'shows counts that fit as they are, once' do
      log_bass
      expect(stream_tally.at_css('.m3-bite-mode__summary').inner_html).to eq('1 Largemouth Bass this session')
    end

    it 'has no Mark Spot button over the species buttons, on the web or in the iOS app' do
      [{}, native].each do |headers|
        get(bite_catches_path(spot_id: spot.id), headers:)
        expect(page.css('.m3-fab--mark-spot, body.has-mark-spot-fab')).to be_empty

        get(spots_path, headers:)
        expect(page.at_css('body.has-mark-spot-fab .m3-fab--mark-spot')).to be_present
      end
    end

    it 'flag off keeps the Mark Spot button' do
      flag_off!
      [{}, native].each do |headers|
        get(bite_catches_path(spot_id: spot.id), headers:)
        expect(page.at_css('body.has-mark-spot-fab .m3-fab--mark-spot')).to be_present
      end
    end

    it 'is the same page in the iOS app' do
      get bite_catches_path(spot_id: spot.id), headers: native

      expect(response.body).to include('hotwire-native')
      expect(root['data-controller']).to eq('offline-bite catch-zone')
      expect(angler_ids).to eq([user.id.to_s])
    end

    it "flag off renders today's bite page" do
      flag_off!
      get bite_catches_path(spot_id: spot.id)

      expect(response).to have_http_status(:ok)
      # The phone's time zone (S2F-231, flag catch_local_time) goes with a plain tap too.
      expect(root.to_h).to eq('class' => 'm3-bite-mode', 'data-controller' => 'catch-zone')
      expect(root.css('> *').map { |node| node['id'] || node['class'] })
        .to eq(%w[header bite_tally bite_bait m3-bite-mode__species m3-bite-mode__other m3-bite-mode__bait-change
                  m3-bite-mode__footer])
      expect(response.body).not_to include('Undo last')
      expect(response.body).not_to include('saved on this phone', 'offline-bite', 'm3-bite-mode__line')
    end

    it "flag off keeps today's tally after a tap and an undo" do
      flag_off!
      log_bass
      expect(stream_tally.css('> *').map { |node| node['class'].split.last })
        .to eq(%w[m3-bite-mode__summary button_to m3-bite-mode__last-action])
      expect(stream_tally.at_css('.m3-bite-mode__undo').to_h.keys).not_to include('disabled', 'data-saved')

      undo_last
      expect(stream_tally.at_css('.m3-bite-mode__undo')).to be_nil
    end
  end

  # S2F-203: what offline_catch_form_controller.js needs of the catch form.
  describe 'the catch form' do
    let(:hint) do
      'No signal? A catch without a photo, notes or conditions is saved on this phone and sent later. ' \
        'You need signal to open this page.'
    end

    def form = page.at_css('form.m3-form--catch')

    def names
      %w[client_uuid catch[fish_id] catch[spot_id] catch[bait_used] catch[length] catch[weight]
         catch[caught_at] catch[weather_conditions] catch[notes] catch[photo] catch[public]]
    end

    # The form without anything this card put in it.
    def without_queue(form)
      form.css('[data-offline-catch-form-target]').remove
      form.css('p').each { |line| line.remove if line.text.squish == hint }
      without_controller(form)
      same_every_time(form.to_html)
    end

    def without_controller(form)
      form.keys.grep(/\Adata-offline/).each { |name| form.delete(name) }
      %w[data-controller data-action].each do |name|
        form[name] = form[name].split.grep_v(/offline-catch-form/).join(' ')
      end
    end

    def same_every_time(html)
      html.gsub(/\s+/, ' ').gsub('> <', '><').gsub(/name="authenticity_token" value="[^"]*"/, '')
    end

    before { sign_in user }

    it 'has every part the controller uses, on the web and in the iOS app' do
      create(:catch, user:, spot:, fish: bass, bait_used: 'Senko', caught_at: 1.hour.ago)
      [{}, native].each do |headers|
        get(new_catch_path, headers:)

        expect(form['data-controller'].split).to eq(%w[file-preview catch-prefill offline-catch-form])
        expect(form['data-action'].split.grep(/offline-catch-form/))
          .to eq(%w[turbo:submit-start->offline-catch-form#start turbo:submit-end->offline-catch-form#end
                    pageshow@window->offline-catch-form#shown submit->offline-catch-form#submit])
        expect(form.css('[name]').pluck('name')).to include(*names, 'prefill[spot_id]', 'prefill[bait]')
        expect(form.at_css('[name=client_uuid]').to_h)
          .to include('type' => 'hidden', 'data-offline-catch-form-target' => 'uuid', 'autocomplete' => 'off')
        expect(form.at_css('[name=client_uuid]')['value']).to be_blank
        expect(page.css(form['data-offline-catch-form-combobox-outlet']).pluck('data-controller')).to eq(['combobox'])
        expect(page.css(form['data-offline-catch-form-catch-prefill-outlet']).to_a).to eq([form])
        expect(form.at_css(%([data-value="#{bass.id}"]))['data-label']).to eq('Largemouth Bass')
        # The fields it empties, and the one that has the share tick.
        expect(form.css('[label]:not([name*=spot])').map { |field| field['name'] || field['role'] })
          .to eq(%w[combobox catch[caught_at] catch[weight] catch[length] catch[bait_used] catch[weather_conditions]
                    catch[notes]])
        expect(form.css("[name*=public][value='1']").map(&:name)).to eq(['md-checkbox'])
      end
    end

    it 'says what waits on the phone, with room for the answer next to Save' do
      get new_catch_path

      expect(form.text.squish).to include(hint)
      expect(form.css('[role=status]').pluck('data-offline-catch-form-target')).to eq(['status'])
      status = form.at_css('[role=status]')
      expect(status.text).to eq('')
      expect(status.to_h).to include(
        'data-saved' => 'Saved on this phone. It will be sent when you have signal.',
        'data-not-saved' => 'Not saved yet. Keep this page open and tap Save again when you have signal.',
        'data-edited' => 'Saved on this phone as it was when you tapped Save. What you changed since is still here: ' \
                         'Save logs it as another catch.'
      )
    end

    it 'keeps the queue when the server shows the form again' do
      post catches_path, headers: turbo,
                         params: { client_uuid: uuid, catch: { spot_id: spot.id, caught_at: start.iso8601 } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(form['data-controller']).to include('offline-catch-form')
      # A new one is made by the phone: that catch was not saved.
      expect(response.body).not_to include(uuid)
    end

    it "flag off renders today's catch form" do
      create(:catch, user:, spot:, fish: bass, bait_used: 'Senko', caught_at: 1.hour.ago)
      get new_catch_path
      flag_on = without_queue(form)
      flag_off!
      get new_catch_path

      expect(response.body).not_to include('offline-catch-form', 'client_uuid', 'No signal?')
      expect(form['data-action'])
        .to eq('turbo:submit-start->file-preview#submitStart turbo:submit-end->file-preview#submitEnd')
      expect(form.css('[role=status]')).to be_empty
      expect(without_queue(form)).to eq(flag_on)
    end

    it 'the edit form never queues' do
      mine = create(:catch, user:, spot:, fish: bass)
      get edit_catch_path(mine)
      expect(form['data-controller']).to eq('file-preview')
      expect(response.body).not_to include('offline-catch-form', 'client_uuid', 'No signal?')

      patch catch_path(mine), params: { catch: { fish_id: '' } }, headers: turbo
      expect(response).to have_http_status(:unprocessable_content)
      expect(form['data-controller']).to eq('file-preview')
    end
  end

  # S2F-202: what offline_waiting_controller.js fills, the same whatever the
  # flag's stage. spec/javascript/offline_queue/support.js holds a copy.
  describe "the logbook's card for waiting catches" do
    def card = page.at_css('[data-controller~="offline-waiting"]')

    before { sign_in user }

    it 'is hidden and holds no catch, on the web and in the iOS app, with the flag on or off' do
      get catches_path
      flag_on = card.to_html
      expect(card['hidden']).not_to be_nil
      expect(card.at_css('ul').children).to be_empty
      expect(response.body.index('id="next_step"')).to be < response.body.index('offline-waiting')
      expect(response.body.index('offline-waiting')).to be < response.body.index('id="catches"')

      flag_off!
      [{}, native].each do |headers|
        get(catches_path, headers:)
        expect(card.to_html).to eq(flag_on)
      end
    end

    it 'has every part the controller fills' do
      get catches_path

      expect(card.to_h).to include('data-action' => 'offline-waiting:empty->dismissible#close',
                                   'data-dismissible-focus-target-value' => '#catches')
      targets = %w[title advice list row].map { |name| card.at_css("[data-offline-waiting-target=#{name}]") }
      expect(targets).to all(be_present)
      row = Nokogiri::HTML5.fragment(targets.last.inner_html)
      expect(row.css('[data-slot]').pluck('data-slot')).to eq(%w[species time reason actions form remove])
      expect(row.at_css('[data-slot=form]')['href']).to eq(new_catch_path)
      expect(row.at_css('[data-slot=remove]')['data-action']).to eq('offline-waiting#remove')
      expect(card.at_css("a[href='#{catches_path}']").text).to eq('Refresh')
    end
  end

  # offline_queue/sign_out.js finds these forms by address and method.
  it 'the forms that sign out or delete the account are the ones the phone listens to' do
    sign_in user
    leaving = lambda do |path|
      get path
      page.css('form:has(input[name=_method][value=delete])').pluck('action')
    end

    expect(leaving.call(menu_path)).to eq(['/users/sign_out'])
    expect(leaving.call(edit_user_registration_path)).to eq(['/users/sign_out', '/users'])
  end

  # The phone clears its queue only for a page that says the account is gone,
  # and that says nothing else.
  describe 'the page after "Delete Account"' do
    def marks = page.css('[data-account-deleted]')

    def delete_account(headers)
      delete(user_registration_path, headers:)
      follow_redirect!(headers:)
    end

    it 'says the account is gone, on the web and in the iOS app' do
      [{}, native].each do |headers|
        angler = create(:user)
        sign_in angler
        delete_account(headers)
        expect(User.exists?(angler.id)).to be(false)
        expect(marks.map { |mark| [mark['data-account-deleted'], mark.text.squish] })
          .to eq([['', I18n.t('devise.registrations.destroyed')]])
      end
    end

    it 'does not when nobody was signed in or the terms are not agreed, and nothing is deleted' do
      user.update_columns(agreed_to_terms: false)
      [{}, native].each do |headers|
        delete_account(headers)
        expect(response).to have_http_status(:ok)
        expect(marks).to be_empty

        sign_in user
        delete_account(headers)
        expect(response).to have_http_status(:ok)
        expect(page.text).to include('Please agree to terms and conditions.')
        expect(marks).to be_empty
        expect(User.exists?(user.id)).to be(true)
      end
    end

    it 'is not on the page after a sign-out' do
      sign_in user
      delete destroy_user_session_path
      follow_redirect!
      expect(page.text).to include('Signed out successfully.')
      expect(marks).to be_empty
    end
  end

  describe 'whose queue it is' do
    it 'signed-in pages carry the angler id whatever the flag' do
      sign_in user
      get spots_path
      expect(angler_ids).to eq([user.id.to_s])

      flag_off!
      get spots_path
      expect(angler_ids).to eq([user.id.to_s])
      get spots_path, headers: native
      expect(response.body).to include('hotwire-native')
      expect(angler_ids).to eq([user.id.to_s])
    end

    it 'signed-out and public pages carry none' do
      get new_user_session_path
      expect(response).to have_http_status(:ok)
      expect(angler_ids).to be_empty
      get new_user_session_path, headers: native
      expect(angler_ids).to be_empty

      sign_in user
      get faq_path
      expect(response).to have_http_status(:ok)
      expect(angler_ids).to be_empty
    end
  end

  # What offline_queue/sender.js sends: a JSON body, whatever the flag.
  describe "the sender's requests" do
    let(:sent) do
      { client_uuid: uuid, angler_id: user.id.to_s, spot_id: spot.id.to_s, since: start.to_i.to_s,
        fish_id: bass.id.to_s, bait: '', caught_at: '2026-06-01T03:15:30.250Z', late: 1 }
    end

    before { sign_in user }

    it 'a late tap is saved at its own time, and its undo removes it, with the flag off too' do
      flag_off!
      post bite_catches_path, params: sent, as: :json
      expect(page).to include('client_uuid' => uuid, 'result' => 'saved')
      expect(user.catches.sole).to have_attributes(caught_at: Time.utc(2026, 6, 1, 3, 15, 30.25r), sent_late: true,
                                                   public: false, bait_used: nil, logged_via: 'bite_mode')

      delete bite_last_catches_path, params: sent.slice(:client_uuid, :angler_id, :spot_id, :since), as: :json
      expect(page).to include('client_uuid' => uuid, 'result' => 'removed')
      expect(user.catches.count).to eq(0)
    end

    # "When?" as typed, without seconds or a zone, is read as UTC.
    it 'a late form catch is saved as it was filled in, once, with the flag off too' do
      flag_off!
      late = { client_uuid: uuid, angler_id: user.id.to_s, late: 1,
               catch: { fish_id: bass.id.to_s, spot_id: spot.id.to_s, bait_used: 'Senko', length: '18', weight: '',
                        caught_at: '2026-05-31T22:15', public: true } }
      2.times { post catches_path, params: late, as: :json }

      expect(page).to eq('client_uuid' => uuid, 'result' => 'already_saved')
      expect(user.catches.sole).to have_attributes(
        fish: bass, spot:, bait_used: 'Senko', length: 18.0, weight: nil, public: true, sent_late: true,
        caught_at: Time.utc(2026, 5, 31, 22, 15), logged_via: nil, notes: nil, weather_conditions: nil
      )
    end

    it 'a late form catch without a spot or a share choice is private and has none' do
      post catches_path, params: { client_uuid: uuid, angler_id: user.id.to_s, late: 1,
                                   catch: { fish_id: bass.id.to_s, spot_id: '', bait_used: '', length: '', weight: '',
                                            caught_at: '2026-06-01T06:04', public: false } }, as: :json

      expect(page).to include('result' => 'saved')
      expect(user.catches.sole).to have_attributes(spot: nil, public: false, caught_at: start)
    end

    it 'the answer brings the tally of the new layout' do
      post bite_catches_path, params: sent, as: :json

      answer = Nokogiri::HTML5.fragment(page['tally_html'])
      expect(answer.at_css('#bite_tally .m3-bite-mode__line').text.strip).to eq('Logged Largemouth Bass.')
      expect(answer.at_css('.m3-bite-mode__undo')['data-saved']).to eq('2026-06-01T03:15:30.250Z')
    end
  end
end

# frozen_string_literal: true

require 'rails_helper'

# S2F-230 (flag catch_local_time): "When?" on the catch form is the angler's
# own time, the catch is stored at that moment, and every date shows the day it
# was where the fish was caught. The phone's half is catch_zone_controller.js.
RSpec.describe 'Catch times in the angler\'s zone', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:bass) { create(:fish, name: 'Largemouth Bass') }
  let(:los_angeles) { 'America/Los_Angeles' }
  let(:new_york) { 'America/New_York' }
  let(:turbo) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
  # December 26, 8:44 PM in Los Angeles.
  let(:now) { Time.utc(2026, 12, 27, 4, 44, 31) }
  # Not user.catches: sign_in shares the object, with the catch a refused save built.
  let(:saved) { Catch.where(user:).sole }

  before { sign_in user }

  around { |example| travel_to(now) { example.run } }

  def flag_off!
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:catch_local_time, anything).and_return(false)
  end

  def page = response.parsed_body

  def when_shown = page.at_css('[name="catch[caught_at]"]')['value']

  def zone_field = page.at_css('[name="catch[caught_at_zone]"]')

  def log(caught_at, zone: nil, **fields)
    post catches_path, params: { catch: { fish_id: bass.id, caught_at:, caught_at_zone: zone, **fields }.compact }
  end

  def logged(at, zone: nil, **attrs)
    create(:catch, :spotless, user:, fish: bass, caught_at: at, caught_at_zone: zone, **attrs)
  end

  def card_text(record = saved)
    get catches_path
    page.at_css("#catch_#{record.id}").text.squish
  end

  describe 'a new catch' do
    it 'opens with a blank zone for the phone to fill in, and the time in UTC until then' do
      get new_catch_path

      expect(when_shown).to eq('2026-12-27T04:44')
      expect(zone_field.to_h).to include('type' => 'hidden', 'data-controller' => 'catch-zone')
      expect(zone_field['value'].to_s).to eq('')
      # Or a browser that restores the page puts the zone back next to the UTC time.
      expect(zone_field['autocomplete']).to eq('off')
    end

    [['America/New_York', '2026-12-26T20:30', Time.utc(2026, 12, 27, 1, 30)],
     ['America/Los_Angeles', '2026-12-26T20:30', Time.utc(2026, 12, 27, 4, 30)]].each do |zone, typed, moment|
      it "stores an evening catch at the right moment and shows its day (#{zone})" do
        log(typed, zone:)

        expect(saved).to have_attributes(caught_at: moment, caught_at_zone: zone)
        expect(card_text).to include('Dec 26, 2026')
        expect(card_text).not_to include('Dec 27')
      end
    end

    it 'shows the day in the card of the turbo stream too' do
      fields = { fish_id: bass.id, caught_at: '2026-12-26T20:30', caught_at_zone: new_york }
      post catches_path, params: { catch: fields }, headers: turbo

      expect(response.body).to include('Dec 26, 2026')
    end

    it 'stores an old zone name under its current one' do
      log('2026-12-26T20:30', zone: 'America/Indianapolis')

      expect(saved).to have_attributes(caught_at: Time.utc(2026, 12, 27, 1, 30),
                                       caught_at_zone: 'America/Indiana/Indianapolis')
    end

    it 'keeps an ISO time with Z as that moment' do
      log('2026-12-27T04:30:15.000Z', zone: los_angeles)

      expect(saved.caught_at).to eq(Time.utc(2026, 12, 27, 4, 30, 15))
    end
  end

  describe 'a refused save' do
    def zone_after_refusal
      expect(response).to have_http_status(:unprocessable_content)
      zone_field.to_h.slice('value', 'data-controller')
    end

    it 'a refused save shows the time as sent, in its zone' do
      log('2026-12-24T19:05', zone: 'America/Indianapolis', fish_id: '')

      expect(when_shown).to eq('2026-12-24T19:05')
      expect(zone_after_refusal).to eq('value' => 'America/Indiana/Indianapolis')

      log(when_shown, zone: zone_field['value'])
      expect(saved.caught_at).to eq(Time.utc(2026, 12, 25, 0, 5))
    end

    ['', 'soon'].each do |sent|
      it "a refused save with an empty When? shows the current time in the accepted zone (#{sent.inspect})" do
        log(sent, zone: los_angeles)

        expect(when_shown).to eq('2026-12-26T20:44')
        expect(zone_after_refusal).to eq('value' => los_angeles)

        log(when_shown, zone: zone_field['value'])
        expect(saved.caught_at).to eq(now.change(sec: 0))
      end
    end

    it 'without an accepted zone it is UTC, as before, with no zone field' do
      log('', zone: 'Mars/Olympus')

      expect(response).to have_http_status(:unprocessable_content)
      expect(when_shown).to eq('2026-12-27T04:44')
      expect(zone_field).to be_nil
    end

    it 'a refused edit shows the time in the stored zone, now when it was emptied' do
      record = logged(Time.utc(2026, 12, 20, 3, 15, 40), zone: los_angeles)

      patch catch_path(record), params: { catch: { caught_at: '2026-12-18T21:00', fish_id: '' } }
      expect(response).to have_http_status(:unprocessable_content)
      expect(when_shown).to eq('2026-12-18T21:00')
      expect(zone_field).to be_nil

      patch catch_path(record), params: { catch: { caught_at: '' } }
      expect(when_shown).to eq('2026-12-26T20:44')
      patch catch_path(record), params: { catch: { caught_at: when_shown } }
      expect(record.reload.caught_at).to eq(now.change(sec: 0))
    end
  end

  describe 'an edit' do
    def save_untouched(record)
      get edit_catch_path(record)
      expect(zone_field).to be_nil
      shown = when_shown
      patch catch_path(record), params: { catch: { caught_at: shown, notes: 'Under the dock' } }
      expect(record.reload.notes).to eq('Under the dock')
      shown
    end

    it 'an edit that leaves When? alone keeps caught_at (zoned, old, the repeated hour)' do
      moments = {
        Time.utc(2026, 12, 20, 3, 15, 40.5r) => [los_angeles, '2026-12-19T19:15'],
        Time.utc(2026, 12, 20, 3, 15, 41) => [nil, '2026-12-20T03:15'],
        Time.utc(2026, 11, 1, 6, 30, 12) => [new_york, '2026-11-01T01:30'] # the second 1:30 AM
      }
      moments.each do |moment, (zone, shown)|
        record = logged(moment, zone:)

        expect(save_untouched(record)).to eq(shown)
        expect(record).to have_attributes(caught_at: moment, caught_at_zone: zone)
      end
    end

    it "a changed time is read in the catch's zone" do
      record = logged(Time.utc(2026, 12, 20, 3, 15), zone: los_angeles)

      patch catch_path(record), params: { catch: { caught_at: '2026-12-19T20:30' } }

      expect(record.reload.caught_at).to eq(Time.utc(2026, 12, 20, 4, 30))
    end

    it 'a changed time is read in UTC, as the form showed it, when the server no longer knows the stored zone' do
      record = logged(Time.utc(2026, 12, 20, 3, 15), zone: los_angeles)
      # In SQL: the model would drop the name on its way in.
      Catch.where(id: record.id).update_all("caught_at_zone = 'Gone/Zone'")
      expect(record.reload.caught_at_zone).to eq('Gone/Zone')

      get edit_catch_path(record)
      expect(when_shown).to eq('2026-12-20T03:15')

      patch catch_path(record), params: { catch: { caught_at: '2026-12-19T20:30' } }

      expect(response).to redirect_to(catches_path)
      expect(record.reload.caught_at).to eq(Time.utc(2026, 12, 19, 20, 30))
    end

    it 'never takes a zone' do
      zoned = logged(Time.utc(2026, 12, 20, 3, 15), zone: los_angeles)
      old = logged(Time.utc(2026, 12, 20, 3, 15))

      [zoned, old].each do |record|
        patch catch_path(record), params: { catch: { caught_at: '2026-12-19T20:30', caught_at_zone: new_york } }
      end

      expect(zoned.reload).to have_attributes(caught_at: Time.utc(2026, 12, 20, 4, 30), caught_at_zone: los_angeles)
      expect(old.reload).to have_attributes(caught_at: Time.utc(2026, 12, 19, 20, 30), caught_at_zone: nil)
    end

    it 'without When? keeps the time' do
      record = logged(Time.utc(2026, 12, 20, 3, 15, 40), zone: los_angeles)
      patch catch_path(record), params: { catch: { notes: 'Under the dock' } }
      expect(record.reload).to have_attributes(caught_at: Time.utc(2026, 12, 20, 3, 15, 40), notes: 'Under the dock')
    end
  end

  describe 'without a zone' do
    it 'a catch without a zone is read and shown as before' do
      record = logged(Time.utc(2026, 12, 27, 1, 30))
      expect(card_text(record)).to include('Dec 27, 2026')

      get edit_catch_path(record)
      expect(when_shown).to eq('2026-12-27T01:30')
      patch catch_path(record), params: { catch: { caught_at: '2026-12-27T02:30' } }
      expect(record.reload).to have_attributes(caught_at: Time.utc(2026, 12, 27, 2, 30), caught_at_zone: nil)
    end

    # The blank field is sent, and "When?" is as the server opened it.
    it 'no JavaScript: the time is read as UTC and no zone is kept' do
      get new_catch_path
      log(when_shown, zone: zone_field['value'].to_s)

      expect(saved).to have_attributes(caught_at: now.change(sec: 0), caught_at_zone: nil)
    end

    it 'an unknown zone is dropped' do
      ['Mars/Olympus', 'Eastern Time (US & Canada)', '../../etc/passwd', 'x' * 5_000].each do |zone|
        log('2026-12-26T20:30', zone:)

        expect(response).to redirect_to(catches_path)
        expect(user.catches.order(:id).last)
          .to have_attributes(caught_at: Time.utc(2026, 12, 26, 20, 30), caught_at_zone: nil)
      end
    end

    it 'a zone that is not text is dropped' do
      post catches_path, params: { catch: { fish_id: bass.id, caught_at: '2026-12-26T20:30',
                                            caught_at_zone: { a: new_york } } }

      expect(saved).to have_attributes(caught_at: Time.utc(2026, 12, 26, 20, 30), caught_at_zone: nil)
    end
  end

  describe 'with catch_local_time off' do
    before { flag_off! }

    it "flag off: today's form, zoned catches still right" do
      get new_catch_path
      expect(when_shown).to eq('2026-12-27T04:44')
      expect(zone_field).to be_nil
      expect(response.body).not_to include('catch-zone')

      record = logged(Time.utc(2026, 12, 27, 1, 30, 20), zone: new_york)
      expect(card_text(record)).to include('Dec 26, 2026')
      get edit_catch_path(record)
      expect(when_shown).to eq('2026-12-26T20:30')
      patch catch_path(record), params: { catch: { caught_at: '2026-12-26T21:30' } }
      expect(record.reload.caught_at).to eq(Time.utc(2026, 12, 27, 2, 30))
    end

    it 'flag off: a form opened earlier is read in its zone' do
      log('2026-12-26T20:30', zone: los_angeles, fish_id: '')
      expect([when_shown, zone_field['value']]).to eq(['2026-12-26T20:30', los_angeles])

      log(when_shown, zone: zone_field['value'])
      expect(saved).to have_attributes(caught_at: Time.utc(2026, 12, 27, 4, 30), caught_at_zone: los_angeles)
    end
  end

  # May 31, 2026, 8:30 PM in Los Angeles is June 1 in UTC.
  describe 'every place a catch date shows uses its own day' do
    let(:evening) { Time.utc(2026, 6, 1, 3, 30) }
    let(:spot) { create(:spot, :public, users: [user], city: 'Duluth', state: 'Minnesota') }

    def spot_panel
      get spot_path(spot)
      page.at_css('#spot_patterns').text.squish
    end

    it 'the catch page' do
      get catch_path(logged(evening, zone: los_angeles))
      expect(response.body).to include('May 31, 2026')
      expect(response.body).not_to include('Jun 1, 2026')
    end

    it 'Your species' do
      logged(evening, zone: los_angeles, length: 20)
      get catches_path
      expect(page.at_css('#your_species').text).to include('May 31, 2026')
    end

    it 'the season page: the month and the date of the best' do
      3.times { logged(evening, zone: los_angeles, length: 20) }
      get season_review_path(2026)

      expect(page.at_css('#season_species').text).to include('May 31, 2026')
      expect(page.css('#season_months tbody tr').map { |row| row.at_css('td:last-child').text.to_i })
        .to eq([0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0])
    end

    it 'the personal best notice' do
      logged(evening, zone: los_angeles, length: 20, weight: nil)
      log('2026-12-26T20:30', zone: los_angeles, length: 22)
      expect(flash[:notice]).to include('(was 20 in, May 2026)')
    end

    it 'What works here: best months and the personal best' do
      3.times { |i| logged(evening, zone: los_angeles, spot:, length: 20 + i) }
      expect(spot_panel).to include('Best months: May', '(May 31, 2026)')
    end

    # At 8:44 PM on December 26 a catch of that morning is today's, though in
    # UTC it was yesterday; one of 11 PM the evening before is not.
    it 'What works here: the last catch' do
      3.times { logged(Time.utc(2026, 12, 26, 15), zone: los_angeles, spot:) }
      expect(spot_panel).to end_with('Last catch today')

      user.catches.update_all(caught_at: Time.utc(2026, 12, 26, 7))
      expect(spot_panel).to end_with('Last catch about 22 hours ago')
    end

    it 'the catch picker on the spot form' do
      logged(evening, zone: los_angeles)
      get new_spot_path
      expect(page.at_css('.m3-catch-attach').to_html).to include('May 31, 2026')
    end

    it 'the shared catch page and its description, signed out' do
      record = logged(evening, zone: los_angeles, public: true, spot:)
      sign_out user
      get catch_share_path(CatchShare.token_for(record))

      expect(page.at_css('.m3-catch-share__facts').text).to include('May 31, 2026')
      expect(page.at_css('meta[name="description"]')['content']).to end_with('on May 31, 2026.')
    end

    it 'the win-back email' do
      logged(evening, zone: los_angeles)
      mail = WinbackMailer.recap(user.id)
      html = mail.html_part&.decoded || mail.body.decoded
      expect(html).to include('May 31, 2026')
      expect(mail.to_s).not_to include('Los_Angeles')
    end
  end

  # S2F-231: the same for a tap in bite mode, and for a catch the phone kept.
  describe 'bite mode and catches sent late' do
    let(:spot) { create(:spot, users: [user], name: 'Dawn Cove') }
    let(:json) { { 'Accept' => 'application/json' } }
    let(:uuid) { '0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11' }

    # Read again each time: several of these log more than one catch, in turn.
    def saved = Catch.where(user:).sole

    # So that the same UUID can be sent again.
    def forget_saved
      saved.destroy!
      DeletedCatchUuid.delete_all
    end

    # What a species button sends.
    def tap(zone = nil, headers: turbo, **fields)
      params = { spot_id: spot.id, since: now.to_i - 60, bait: 'Worm', fish_id: bass.id, caught_at_zone: zone }
      post bite_catches_path, headers:, params: params.merge(fields).compact
    end

    # What the phone sends for a fish it kept (offline_queue/sender.js).
    def tap_from_phone(caught_at, zone = nil, **)
      tap(zone, headers: json, client_uuid: uuid, angler_id: user.id, caught_at:, **)
    end

    def form_catch_from_phone(caught_at, zone = nil)
      fields = { fish_id: bass.id, spot_id: spot.id, bait_used: 'Worm', length: '18', caught_at:,
                 caught_at_zone: zone, public: false }
      post catches_path, as: :json, params: { client_uuid: uuid, angler_id: user.id, late: 1, catch: fields.compact }
    end

    def time_on_edit_form
      get edit_catch_path(saved)
      when_shown
    end

    def bite_page
      get bite_catches_path(spot_id: spot.id)
      page.at_css('.m3-bite-mode')
    end

    def forms_with_zone(html) = html.css('form').select { |form| form.at_css('[name*=zone]') }

    it 'each form that logs a fish, and no other, has a blank zone field for the phone to fill in' do
      logged(now - 1.hour, spot:)
      bite = bite_page
      logging = bite.css('form').reject { |form| form['method'] == 'get' || form.at_css('[name=_method]') }

      expect(logging.size).to be > 1
      expect(forms_with_zone(bite)).to eq(logging)
      logging.each do |form|
        expect(form.at_css('[name=caught_at_zone]').to_h)
          .to include('type' => 'hidden', 'value' => '', 'autocomplete' => 'off')
      end
      expect(bite['data-controller'].split).to eq(%w[offline-bite catch-zone])
    end

    it 'the zone field does not need the offline queue' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:offline_catch_queue, anything).and_return(false)

      expect(bite_page['data-controller']).to eq('catch-zone')
      expect(forms_with_zone(bite_page)).not_to be_empty
    end

    it 'bite mode stores the zone (page form, JSON)' do
      tap(los_angeles)
      expect(saved).to have_attributes(caught_at: now, caught_at_zone: los_angeles, logged_via: 'bite_mode')

      forget_saved
      tap_from_phone('2026-12-27T04:40:10.000Z', 'America/Indianapolis')
      expect(response.parsed_body['result']).to eq('saved')
      expect(saved).to have_attributes(caught_at: Time.utc(2026, 12, 27, 4, 40, 10), sent_late: false,
                                       caught_at_zone: 'America/Indiana/Indianapolis')
    end

    it 'the iOS app and a plain form store it too' do
      [{ 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }, {}].each do |headers|
        tap(new_york, headers:)
        expect(response).to have_http_status(:see_other)
        expect(saved.caught_at_zone).to eq(new_york)
        forget_saved
      end
    end

    { 'America/New_York' => '2026-12-26T23:44', 'America/Los_Angeles' => '2026-12-26T20:44' }.each do |zone, local|
      it "an evening tap shows its own day (#{zone})" do
        tap(zone)

        expect(card_text).to include('Dec 26, 2026')
        expect(card_text).not_to include('Dec 27')
        expect(time_on_edit_form).to eq(local)
      end
    end

    # Late on December 25 in Los Angeles, and both nights the clocks change in New York.
    describe 'a late catch keeps its zone (form, bite mode)' do
      [['America/Los_Angeles', Time.utc(2026, 12, 27), '2026-12-26T06:30:15.000Z', '2026-12-25T22:30', 'Dec 25, 2026'],
       ['America/New_York', Time.utc(2026, 11, 1, 16), '2026-11-01T05:30:00.000Z', '2026-11-01T01:30', 'Nov 1, 2026'],
       ['America/New_York', Time.utc(2026, 11, 1, 16), '2026-11-01T06:30:00.000Z', '2026-11-01T01:30', 'Nov 1, 2026'],
       ['America/New_York', Time.utc(2026, 11, 2, 16), '2026-11-02T04:30:00.000Z', '2026-11-01T23:30', 'Nov 1, 2026'],
       ['America/New_York', Time.utc(2026, 3, 8, 16), '2026-03-08T07:30:00.000Z', '2026-03-08T03:30', 'Mar 8, 2026'],
       ['America/New_York', Time.utc(2026, 3, 9, 16), '2026-03-09T03:30:00.000Z', '2026-03-08T23:30', 'Mar 8, 2026']]
        .each do |zone, sent_at, moment, local, day|
        it "#{moment} is #{local} in #{zone}" do
          travel_to(sent_at)
          [-> { form_catch_from_phone(moment, zone) }, -> { tap_from_phone(moment, zone, late: 1) }].each do |send_it|
            send_it.call

            expect(saved).to have_attributes(caught_at: Time.iso8601(moment), caught_at_zone: zone, sent_late: true)
            expect(card_text).to include(day)
            expect(time_on_edit_form).to eq(local)
            forget_saved
          end
        end
      end
    end

    it 'a late catch without a zone is read as UTC' do
      form_catch_from_phone('2026-12-26T20:30')
      expect(saved).to have_attributes(caught_at: Time.utc(2026, 12, 26, 20, 30), caught_at_zone: nil, sent_late: true)

      forget_saved
      tap_from_phone('2026-12-27T01:30:00.000Z', late: 1)
      expect(saved).to have_attributes(caught_at: Time.utc(2026, 12, 27, 1, 30), caught_at_zone: nil, sent_late: true)
      expect(card_text).to include('Dec 27, 2026')
    end

    it 'a late time without Z is UTC, also when a zone comes with it' do
      form_catch_from_phone('2026-12-26T20:30', los_angeles)
      expect(saved).to have_attributes(caught_at: Time.utc(2026, 12, 26, 20, 30), caught_at_zone: los_angeles)
    end

    it 'a waiting catch with an unknown zone is saved' do
      ['Mars/Olympus', 'Eastern Time (US & Canada)', 'x' * 5_000, { a: new_york }, [new_york]].each do |zone|
        [-> { form_catch_from_phone('2026-12-26T20:30:00.000Z', zone) },
         -> { tap_from_phone('2026-12-26T20:30:00.000Z', zone) },
         -> { tap(zone) }].each do |send_it|
          send_it.call

          expect(response).to have_http_status(:ok)
          expect(saved.caught_at_zone).to be_nil
          forget_saved
        end
      end
    end

    it 'flag off: bite mode carries no zone field' do
      flag_off!
      bite = bite_page

      expect(forms_with_zone(bite)).to be_empty
      expect(bite['data-controller']).to eq('offline-bite')
      tap
      expect(saved).to have_attributes(caught_at: now, caught_at_zone: nil)
    end

    it 'flag off: a waiting catch keeps its zone' do
      flag_off!
      [-> { form_catch_from_phone('2026-12-27T04:30:00.000Z', los_angeles) },
       -> { tap_from_phone('2026-12-27T04:30:00.000Z', los_angeles, late: 1) }].each do |send_it|
        send_it.call

        expect(saved.caught_at_zone).to eq(los_angeles)
        expect(card_text).to include('Dec 26, 2026')
        forget_saved
      end
    end

    it 'no JavaScript: a tap with the blank field is logged without a zone' do
      tap('')
      expect(saved).to have_attributes(caught_at: now, caught_at_zone: nil)
    end

    it 'bite mode answers and redirects never carry the zone' do
      zone = 'America/Boise'
      seen = []
      see = -> { seen << response.body << response.headers.to_h.to_s }

      tap_from_phone('2026-12-27T04:30:00.000Z', zone)
      see.call
      tap_from_phone('2026-12-27T04:30:00.000Z', zone) # already saved
      see.call
      delete bite_last_catches_path, headers: json, params: { client_uuid: uuid, angler_id: user.id, spot_id: spot.id }
      see.call
      tap(zone)
      expect(response.body).to include('1 Largemouth Bass this session')
      see.call
      tap(zone, headers: {}, fish_id: create(:fish, name: 'Bluegill').id)
      expect(response).to have_http_status(:see_other)
      see.call
      get response.location
      see.call
      delete bite_last_catches_path, headers: turbo, params: { spot_id: spot.id, since: now.to_i - 60 }
      see.call

      expect(seen.join).not_to include('Boise')
      # Its name is only on the blank fields of the bite page.
      expect(seen.reject { |text| text.include?('m3-bite-mode__species') }.join).not_to include('caught_at_zone')
    end

    it 'the zone is filtered from the logs' do
      tap(los_angeles)
      expect(request.filtered_parameters['caught_at_zone']).to eq('[FILTERED]')
    end

    # New Year's Eve, 8:30 PM in Los Angeles: January 1 in UTC.
    it 'the season page counts a tap and a late catch on their own day' do
      travel_to(Time.utc(2027, 1, 1, 4, 30))
      2.times { |i| tap(los_angeles, fish_id: create(:fish, name: "Panfish #{i}").id) }
      form_catch_from_phone('2027-01-01T04:20:00.000Z', los_angeles)
      get season_review_path(2026)

      expect(page.css('#season_months tbody tr').map { |row| row.at_css('td:last-child').text.to_i })
        .to eq(([0] * 11) + [3])
    end
  end

  describe 'the zone stays private' do
    it 'the zone is on no page others see and in no JSON answer' do
      spot = create(:spot, :public, users: [user], name: 'Harbor Pier', city: 'Duluth', state: 'Minnesota')
      record = logged(Time.utc(2026, 12, 26, 3, 30), zone: 'America/Boise', public: true, spot:)
      uuid = SecureRandom.uuid
      fields = { fish_id: bass.id, caught_at: '2026-12-26T20:30', caught_at_zone: 'America/Boise' }
      post catches_path, as: :json, params: { client_uuid: uuid, angler_id: user.id, catch: fields }
      expect(response.parsed_body).to eq('client_uuid' => uuid, 'result' => 'saved')
      sign_out user

      shared = catch_share_path(CatchShare.token_for(record))
      seen = {}
      [shared, public_spot_path(spot)].each { |path| seen[path] = get(path) && response.body }
      follower = create(:user)
      follower.following << user
      sign_in follower
      [feed_path, feed_path(type: 'catches'), discover_path, profile_path(user), profile_path(user, type: 'catches'),
       catch_path(record), shared, spot_path(spot)].each do |path|
        get path
        expect(response).to have_http_status(:ok), path
        seen[path] = response.body
      end

      expect(seen[feed_path(type: 'catches')]).to include('Largemouth Bass')
      expect(seen[catch_path(record)]).to include('Dec 25, 2026')
      seen.each { |path, body| expect(body).not_to match(/Boise|caught_at_zone/), path }
    end
  end
end

# frozen_string_literal: true

require 'rails_helper'

# Bite reports on a spot page (S2F-090): the "How was it?" card, posting and
# deleting one's own reports, and the "Your bite reports here" list, behind
# the spot_bite_reports flag.
RSpec.describe 'Spot bite reports', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 12, 17, 15, 0, 0) }
  let(:owner) { create(:user, display_name: 'Owner Olive') }
  let(:angler) { create(:user, display_name: 'Angler Andy') }
  let(:public_spot) { create(:spot, :public, users: [owner], name: 'Openpier', lat: 45.123456, long: -93.654321) }
  let(:private_spot) { create(:spot, users: [owner], name: 'Secrethole') }

  around { |example| travel_to(now) { example.run } }

  def post_report(spot, **attrs)
    post spot_bite_reports_path(spot), params: { spot_report: { bite: 'slow' }.merge(attrs) }
  end

  def page
    response.parsed_body
  end

  def card
    page.at_css('#bite_reports')
  end

  def own_list
    page.at_css('#own_bite_reports')
  end

  def own_rows
    page.css('#own_bite_reports .m3-bite-report')
  end

  # What ApplicationController#record_not_found answers for a missing id.
  def expect_record_not_found
    expect(response).to redirect_to(spots_path)
    expect(flash[:alert]).to eq('Record not found')
  end

  # The fields the form marks as in error: the bite chips' fieldset, or a text field.
  def invalid_fields
    bite = card.css('fieldset.m3-bite-choices--error').map { 'spot_report[bite]' }
    bite + card.css('[aria-invalid="true"]').map { |node| node['name'] }
  end

  def flag_off!
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:spot_bite_reports, anything).and_return(false)
  end

  describe 'the How was it? card' do
    it 'shows the four choices, the optional fields and who sees the report' do
      sign_in angler
      get spot_path(public_spot)

      expect(response).to have_http_status(:ok)
      expect(card).to be_present
      expect(card.text.squish).to include('How was it?')
      labels = card.css('.m3-bite-choice__label').map { |label| label.text.squish }
      expect(labels).to eq(['Skunked (no bites)', 'Slow', 'Good', 'Hot'])
      expect(card.css('input[type="radio"][name="spot_report[bite]"]').pluck('value'))
        .to eq(%w[none slow good hot])
      note = card.at_css('[name="spot_report[note]"]')
      expect(note['maxlength']).to eq('140')
      ice = card.at_css('[name="spot_report[ice_thickness_in]"]')
      expect(ice.attributes.transform_values(&:value))
        .to include('label' => 'Ice thickness (inches)', 'type' => 'number', 'step' => '0.5', 'min' => '0.5',
                    'max' => '60', 'inputmode' => 'decimal')
      expect(card.text.squish).to include("Seen for 7 days by this spot's owners and anglers who follow you.")
      expect(card.at_css('button[type="submit"], md-filled-button[type="submit"]')&.text&.squish).to eq('Post report')
      form = card.at_css('form')
      expect(form['action']).to eq(spot_bite_reports_path(public_spot))
    end

    it 'never renders coordinates or a map in the bite report partials' do
      create(:spot_report, user: angler, spot: public_spot, bite: :good, ice_thickness_in: 6.5, created_at: 1.day.ago)

      sign_in angler
      get spot_path(public_spot)

      [card, own_list].each do |section|
        expect(section.to_html).not_to include('45.12', '-93.65', 'data-controller="map"')
      end
    end
  end

  describe 'POST /spots/:spot_id/bite_reports' do
    it 'an owner, a share recipient and a member on a public spot can post' do
      recipient = create(:user)
      shared = create(:spot, :shared, users: [owner], name: 'Sharedbay')
      create(:spot_share, spot: shared, user: recipient)

      [[owner, private_spot], [recipient, shared], [angler, public_spot]].each do |member, spot|
        sign_in member
        expect { post_report(spot, bite: 'none', note: 'Nothing doing') }.to change(SpotReport, :count).by(1)
        expect(response).to redirect_to(spot_path(spot, anchor: 'bite_reports'))
        expect(flash[:notice]).to eq('Bite report posted.')
        expect(SpotReport.last).to have_attributes(user_id: member.id, spot_id: spot.id, bite: 'none',
                                                   note: 'Nothing doing')
        sign_out member
      end
    end

    it 'shows the new report at the top of Your bite reports here after the redirect' do
      create(:spot_report, user: angler, spot: public_spot, bite: :good, created_at: 2.days.ago)

      sign_in angler
      post_report(public_spot, bite: 'none', note: 'Wind all day')
      follow_redirect!

      expect(page.text).to include('Bite report posted.')
      expect(own_list.text.squish).to include('Your bite reports here')
      expect(own_rows.first.text.squish).to include('Skunked (no bites)', 'Today', 'Wind all day')
      expect(own_rows.last.text.squish).to include('Good', 'Dec 15')
    end

    it 'saves an ice thickness and never takes the spot or the author from params' do
      other = create(:spot, :public, users: [owner])

      sign_in angler
      post_report(public_spot, bite: 'slow', ice_thickness_in: '6.5', spot_id: other.id, user_id: owner.id)

      expect(SpotReport.last).to have_attributes(spot_id: public_spot.id, user_id: angler.id)
      expect(SpotReport.last.ice_thickness_in).to eq(BigDecimal('6.5'))
    end

    it 'redirects a signed-out visitor' do
      expect { post_report(public_spot) }.not_to change(SpotReport, :count)

      expect(response).to redirect_to(new_user_session_path)
    end

    it 'sends a member without terms to the EULA page' do
      angler.update_column(:agreed_to_terms, false)
      sign_in angler

      expect { post_report(public_spot) }.not_to change(SpotReport, :count)
      expect(response).to redirect_to('/')
      expect(flash[:alert]).to eq('Please agree to terms and conditions.')
    end

    it "another angler's private spot answers 404" do
      sign_in angler

      expect { post_report(private_spot) }.not_to change(SpotReport, :count)
      expect_record_not_found

      post spot_bite_reports_path(spot_id: 0), params: { spot_report: { bite: 'slow' } }
      expect_record_not_found
    end

    it 'blocked either way answers 404' do
      sign_in angler
      Block.create!(blocker: owner, blocked: angler)
      expect { post_report(public_spot) }.not_to change(SpotReport, :count)
      expect_record_not_found

      Block.delete_all
      Block.create!(blocker: angler, blocked: owner)
      expect { post_report(public_spot) }.not_to change(SpotReport, :count)
      expect_record_not_found
    end

    it 'a spot under review answers 404 to a non-owner, and the owner may still post' do
      create(:report, user: create(:user), reportable: public_spot)

      sign_in angler
      expect { post_report(public_spot) }.not_to change(SpotReport, :count)
      expect_record_not_found

      sign_in owner
      expect { post_report(public_spot) }.to change(SpotReport, :count).by(1)
    end

    it 'an admin may post on a spot under review' do
      admin = create(:user, :admin)
      create(:report, user: create(:user), reportable: public_spot)

      sign_in admin
      expect { post_report(public_spot) }.to change(SpotReport, :count).by(1)
    end

    it 'a suspended poster cannot post' do
      allow_any_instance_of(User).to receive(:posting_suspended?).and_return(true)

      sign_in angler
      expect { post_report(public_spot) }.not_to change(SpotReport, :count)
      expect(flash[:alert]).to start_with('Your account is under review')
    end

    it 'an invalid report re-renders with 422' do
      sign_in angler

      [
        [{ bite: '' }, 'spot_report[bite]'],
        [{ note: 'x' * 141 }, 'spot_report[note]'],
        [{ ice_thickness_in: '0' }, 'spot_report[ice_thickness_in]'],
        [{ ice_thickness_in: '61' }, 'spot_report[ice_thickness_in]']
      ].each do |attrs, field|
        expect { post_report(public_spot, **attrs) }.not_to change(SpotReport, :count)
        expect(response).to have_http_status(:unprocessable_content)
        expect(page.text).to include('Openpier')
        expect(card).to be_present
        expect(invalid_fields).to eq([field])
      end
    end

    it 'keeps what the angler typed when re-rendering' do
      sign_in angler
      post_report(public_spot, bite: 'hot', note: 'Pike on tip-ups', ice_thickness_in: '61')

      expect(card.at_css('input[name="spot_report[bite]"][value="hot"]')['checked']).to be_present
      expect(card.at_css('[name="spot_report[note]"]')['value']).to eq('Pike on tip-ups')
      expect(card.at_css('[name="spot_report[ice_thickness_in]"]')['error-text']).to be_present
    end

    it 'a repeat within 6 hours is refused' do
      create(:spot_report, user: angler, spot: public_spot, created_at: 5.hours.ago)

      sign_in angler
      expect { post_report(public_spot) }.not_to change(SpotReport, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(card.text.squish).to include('You reported this spot in the last 6 hours')
    end

    it 'a 21st in a day is refused' do
      SpotReport::DAILY_LIMIT.times do |i|
        create(:spot_report, user: angler, spot: create(:spot, :public, users: [owner]), created_at: i.minutes.ago)
      end

      sign_in angler
      expect { post_report(public_spot) }.not_to change(SpotReport, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(card.text.squish).to include("You've posted 20 bite reports today")
    end
  end

  describe 'Your bite reports here' do
    it "lists only the viewer's own reports, newest first, at most 10" do
      other_spot = create(:spot, :public, users: [owner])
      12.times do |i|
        create(:spot_report, user: angler, spot: public_spot, note: "Mine #{i}", created_at: (i + 1).days.ago)
      end
      create(:spot_report, user: angler, spot: other_spot, note: 'Elsewhere', created_at: 1.hour.ago)
      create(:spot_report, user: owner, spot: public_spot, note: 'The owner wrote this', created_at: 1.hour.ago)

      sign_in angler
      get spot_path(public_spot)

      expect(own_rows.size).to eq(10)
      expect(own_rows.map { |row| row.at_css('.m3-bite-report__note').text.squish })
        .to eq((0..9).map { |i| "Mine #{i}" })
      expect(own_rows.first.text.squish).to include('Yesterday')
      expect(own_rows[1].text.squish).to include('Dec 15')
      expect(own_list.text).not_to include('Elsewhere', 'The owner wrote this', 'Owner Olive', 'Angler Andy')
    end

    it 'shows Under review on a reported one' do
      reported = create(:spot_report, user: angler, spot: public_spot, note: 'Reported one', created_at: 1.day.ago)
      create(:spot_report, user: angler, spot: public_spot, note: 'Fine one', created_at: 2.days.ago)
      create(:report, user: owner, reportable: reported)

      sign_in angler
      get spot_path(public_spot)

      expect(own_rows.first.text.squish).to include('Reported one', 'Under review')
      expect(own_rows.last.text.squish).not_to include('Under review')
    end

    it 'shows the ice line and the state-agency line only on a report with ice' do
      create(:spot_report, user: angler, spot: public_spot, bite: :slow, ice_thickness_in: 6.5, created_at: 1.day.ago)
      create(:spot_report, user: angler, spot: public_spot, bite: :good, created_at: 2.days.ago)

      sign_in angler
      get spot_path(public_spot)

      expect(own_rows.first.text.squish).to include('Ice: 6.5 in (angler-reported, Dec 16)',
                                                    SpotReportsHelper::ICE_DISCLAIMER)
      expect(own_rows.last.text.squish).not_to include('Ice', 'state agency')
    end

    it 'is not rendered without reports of your own' do
      create(:spot_report, user: owner, spot: public_spot)

      sign_in angler
      get spot_path(public_spot)

      expect(card).to be_present
      expect(own_list).to be_nil
      expect(page.text).not_to include('Your bite reports here')
    end

    it 'offers a Delete button that asks first' do
      report = create(:spot_report, user: angler, spot: public_spot, created_at: 1.day.ago)

      sign_in angler
      get spot_path(public_spot)

      form = own_rows.first.at_css("form[action='#{spot_bite_report_path(public_spot, report)}']")
      expect(form['data-turbo-confirm']).to eq('Delete this bite report?')
      expect(form.at_css('input[name="_method"]')['value']).to eq('delete')
      expect(form.at_css('button').text.squish).to eq('Delete')
      expect(form.at_css('button')['class']).to eq('m3-btn m3-btn--text')
    end
  end

  describe 'DELETE /spots/:spot_id/bite_reports/:id' do
    it 'the author can delete' do
      report = create(:spot_report, user: angler, spot: public_spot)

      sign_in angler
      expect { delete spot_bite_report_path(public_spot, report) }.to change(SpotReport, :count).by(-1)
      expect(response).to redirect_to(spot_path(public_spot, anchor: 'bite_reports'))
      expect(flash[:notice]).to eq('Bite report deleted.')
    end

    it "deleting another angler's report answers 404" do
      theirs = create(:spot_report, user: owner, spot: public_spot)

      sign_in angler
      expect { delete spot_bite_report_path(public_spot, theirs) }.not_to change(SpotReport, :count)
      expect_record_not_found
    end

    it 'a report of yours named under another spot answers 404' do
      other = create(:spot, :public, users: [owner])
      mine = create(:spot_report, user: angler, spot: public_spot)

      sign_in angler
      expect { delete spot_bite_report_path(other, mine) }.not_to change(SpotReport, :count)
      expect_record_not_found
    end

    it 'redirects a signed-out visitor' do
      report = create(:spot_report, user: angler, spot: public_spot)

      expect { delete spot_bite_report_path(public_spot, report) }.not_to change(SpotReport, :count)
      expect(response).to redirect_to(new_user_session_path)
    end
  end

  describe 'flag off' do
    it 'flag off: no card, no list, both routes 404' do
      report = create(:spot_report, user: angler, spot: public_spot, created_at: 1.day.ago)
      flag_off!

      sign_in angler
      get spot_path(public_spot)
      expect(response).to have_http_status(:ok)
      expect(card).to be_nil
      expect(own_list).to be_nil
      expect(page.text).not_to include('How was it?', 'Your bite reports here')

      expect { post_report(public_spot) }.not_to change(SpotReport, :count)
      expect_record_not_found
      expect { delete spot_bite_report_path(public_spot, report) }.not_to change(SpotReport, :count)
      expect_record_not_found
    end
  end

  # QA (S2F-090): the independent checks, boundaries and paths the examples
  # above do not name.
  describe 'QA: boundaries, Turbo submits, escaping and other surfaces' do
    let(:turbo) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html, application/xhtml+xml' } }

    it 'accepts the edges: a 140-character note, ice 0.5 and ice 60' do
      sign_in angler

      [{ note: 'n' * 140 }, { ice_thickness_in: '0.5' }, { ice_thickness_in: '60' }].each do |attrs|
        spot = create(:spot, :public, users: [owner])
        expect { post_report(spot, **attrs) }.to change(SpotReport, :count).by(1)
        expect(response).to redirect_to(spot_path(spot, anchor: 'bite_reports'))
      end
      expect(SpotReport.order(:id).last(3).map { |r| [r.note&.length, r.ice_thickness_in] })
        .to eq([[140, nil], [nil, BigDecimal('0.5')], [nil, BigDecimal('60')]])
    end

    it 'a 422 re-render for a non-owner keeps the spot coordinates fuzzed' do
      sign_in angler
      post_report(public_spot, bite: '')

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).not_to include('45.123456', '-93.654321', '45.1234', '-93.6543')
      expect(response.body).to include('Openpier')
    end

    it 'a Turbo submit that is invalid gets the HTML page with 422, not an empty stream' do
      sign_in angler
      post spot_bite_reports_path(public_spot), params: { spot_report: { bite: '', note: 'x' * 141 } }, headers: turbo

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.media_type).to eq('text/html')
      expect(card).to be_present
      expect(invalid_fields).to contain_exactly('spot_report[bite]', 'spot_report[note]')
    end

    it 'a suspended poster submitting with Turbo sees the under-review message and nothing is saved' do
      allow_any_instance_of(User).to receive(:posting_suspended?).and_return(true)

      sign_in angler
      expect do
        post spot_bite_reports_path(public_spot), params: { spot_report: { bite: 'hot' } }, headers: turbo
      end.not_to change(SpotReport, :count)
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(response.body).to include('Your account is under review while reported content is checked.')
    end

    it 'a suspended poster may still delete their own report' do
      report = create(:spot_report, user: angler, spot: public_spot)
      allow_any_instance_of(User).to receive(:posting_suspended?).and_return(true)

      sign_in angler
      expect { delete spot_bite_report_path(public_spot, report) }.to change(SpotReport, :count).by(-1)
    end

    it 'a Turbo submit to a spot the member cannot see answers 404 like a missing id' do
      sign_in angler
      [private_spot.id, 0].each do |spot_id|
        expect do
          post spot_bite_reports_path(spot_id:), params: { spot_report: { bite: 'slow' } }, headers: turbo
        end.not_to change(SpotReport, :count)
        expect(response).to have_http_status(:not_found)
        expect(response.body).to include('Record not found')
      end
    end

    it 'escapes a note: markup reads as text, never as HTML' do
      create(:spot_report, user: angler, spot: public_spot, note: '<b>bold</b><script>alert(1)</script>',
                           created_at: 1.day.ago)

      sign_in angler
      get spot_path(public_spot)

      note = own_rows.first.at_css('.m3-bite-report__note')
      expect(note.css('b, script')).to be_empty
      expect(note.text).to include('<b>bold</b>')
    end

    it 'a blocked member cannot delete a report through a spot they no longer see' do
      mine = create(:spot_report, user: angler, spot: public_spot)
      Block.create!(blocker: owner, blocked: angler)

      sign_in angler
      expect { delete spot_bite_report_path(public_spot, mine) }.not_to change(SpotReport, :count)
      expect_record_not_found
    end

    it 'at the admins stage only an admin gets the card and the routes' do
      stub_const('ENV', ENV.to_h.merge('FEATURE_SPOT_BITE_REPORTS' => 'admins'))
      admin = create(:user, :admin)

      sign_in angler
      get spot_path(public_spot)
      expect(card).to be_nil
      expect { post_report(public_spot) }.not_to change(SpotReport, :count)
      expect_record_not_found
      sign_out angler

      sign_in admin
      get spot_path(public_spot)
      expect(card).to be_present
      expect { post_report(public_spot) }.to change(SpotReport, :count).by(1)
    end

    it 'feed, discover, the sitemap and the public spot pages never show a report or the form' do
      create(:follow, follower: angler, followed: owner)
      create(:spot_report, user: owner, spot: public_spot, bite: :hot, note: 'Qacrewnote',
                           ice_thickness_in: 7.5, created_at: 1.hour.ago)
      create(:spot_report, user: angler, spot: public_spot, bite: :good, note: 'Qaownnote', created_at: 1.hour.ago)

      sign_in angler
      [feed_path, discover_path].each do |path|
        get path
        expect(response).to have_http_status(:ok), path
        expect(response.body).not_to include('Qacrewnote', 'Qaownnote', 'How was it?', 'angler-reported',
                                             'bite_reports')
      end
      sign_out angler

      get '/sitemap.xml'
      expect(response.body).not_to include('bite_reports', 'Qacrewnote')
      get public_spots_path
      expect(response.body).not_to include('Qacrewnote', 'Qaownnote', 'How was it?')
    end
  end
end

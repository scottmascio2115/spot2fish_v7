# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Catches', type: :request do
  let(:user) { create(:user) }
  let(:fish) { create(:fish, name: 'Largemouth Bass') }
  let(:spot) { create(:spot, users: [user], name: 'Secret Lake') }

  describe 'authentication guard' do
    it 'redirects a guest to sign in' do
      get catches_path
      expect(response).to redirect_to(new_user_session_path)
    end

    it 'new sends a user without terms to the EULA page' do
      not_agreed = create(:user).tap { |angler| angler.update_column(:agreed_to_terms, false) }
      own_spot = create(:spot, users: [not_agreed])
      sign_in not_agreed

      get new_catch_path(spot_id: own_spot.id)

      expect(response).to redirect_to('/')
      expect(flash[:alert]).to eq('Please agree to terms and conditions.')
    end
  end

  context 'when signed in' do
    before { sign_in user }

    describe 'GET /catches' do
      it 'lists only the current user catches' do
        create(:catch, user: user, fish: fish, spot: spot)
        create(:catch, user: create(:user))

        get catches_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Largemouth Bass')
      end
    end

    describe 'GET /catches/new' do
      it 'renders the log-a-catch form' do
        spot
        fish
        get new_catch_path
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Log a Catch')
      end

      it 'tells anglers a photo is required for Trophy Case eligibility' do
        spot
        fish
        get new_catch_path
        expect(response.body).to match(/only catches with a photo/i)
        expect(response.body).to include('m3-catch-form__trophy-hint')
      end

      # What the angler can see of the spot select: which options it offers and
      # which one is chosen (the blank prompt is value "").
      def spot_select
        select = response.parsed_body.at_css('md-outlined-select[name="catch[spot_id]"]')
        options = select.css('md-select-option')
        { options: options.map { |option| [option['value'], option.text.strip] },
          selected: options.select { |option| option['selected'] }.pluck('value') }
      end

      def visible_form
        { status: response.status, select: spot_select,
          flash: response.parsed_body.css('.m3-flash, [role="alert"]').map { |node| node.text.strip } }
      end

      describe 'preselecting a spot from ?spot_id=' do
        let(:other_spot) { create(:spot, users: [user], name: 'Back Creek') }

        before do
          spot
          other_spot
        end

        it 'new preselects an own spot from spot_id' do
          get new_catch_path(spot_id: spot.id)

          expect(response).to have_http_status(:ok)
          expect(spot_select[:selected]).to eq([spot.id.to_s])
          expect(spot_select[:options]).to include([spot.id.to_s, 'Secret Lake'], [other_spot.id.to_s, 'Back Creek'])
        end

        it 'new without spot_id leaves the spot blank' do
          get new_catch_path

          expect(response).to have_http_status(:ok)
          expect(spot_select[:selected]).to eq([''])
        end

        it 'new ignores a spot_id the viewer does not own (public, shared, private, missing, junk)' do
          stranger = create(:user)
          public_spot = create(:spot, :public, users: [stranger])
          shared_spot = create(:spot, :shared, users: [stranger])
          create(:spot_share, spot: shared_spot, user: user)
          private_spot = create(:spot, users: [stranger])
          missing_id = Spot.maximum(:id).to_i + 1000

          get new_catch_path
          plain = visible_form

          [public_spot.id, shared_spot.id, private_spot.id, missing_id, 'junk', '-1', ''].each do |id|
            get new_catch_path(spot_id: id)
            expect(visible_form).to eq(plain), "spot_id=#{id.inspect} changed the form"
          end
          expect(plain[:select][:selected]).to eq([''])
        end

        it 'new ignores spot_id when spot_patterns is off' do
          allow(FeatureFlag).to receive(:enabled?).and_call_original
          allow(FeatureFlag).to receive(:enabled?).with(:spot_patterns, anything).and_return(false)

          get new_catch_path(spot_id: spot.id)

          expect(response).to have_http_status(:ok)
          expect(spot_select[:selected]).to eq([''])
        end
      end
    end

    # S2F-100 (flag smart_catch_form): the form opens with the angler's usual
    # species on top, the spot of their catch from the last 12 hours and that
    # spot's recent bait, all from their own catches only.
    describe 'smart catch form' do
      include ActiveSupport::Testing::TimeHelpers

      let(:now) { Time.zone.local(2026, 6, 1, 18, 0, 0) }
      let(:back_creek) { create(:spot, users: [user], name: 'Back Creek') }

      around { |example| travel_to(now) { example.run } }

      def form
        response.parsed_body
      end

      def chosen_spot_ids
        form.at_css('md-outlined-select[name="catch[spot_id]"]').css('md-select-option')
            .select { |option| option['selected'] }.pluck('value')
      end

      def bait_value
        form.at_css('md-outlined-text-field#catch_bait_used')['value']
      end

      # The species list as the angler reads it: headings and options in order.
      def species_rows
        form.css('#catch_fish_id_list > li').map do |li|
          li['role'] == 'presentation' ? "## #{li.text}" : li.text
        end
      end

      # The visible prefill sentences (a hidden line or sentence is not read).
      def prefill_line
        note = form.at_css('#catch_prefill_note')
        return nil if note.nil? || note['hidden']

        note.css('span').reject { |span| span['hidden'] }.map { |span| span.text.squish }
      end

      def own_catch(fish_record, at: nil, ago: 1.hour, bait: nil, **attrs)
        create(:catch, user: user, fish: fish_record, spot: at, caught_at: now - ago, bait_used: bait, **attrs)
      end

      def flag_off
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:smart_catch_form, anything).and_return(false)
      end

      it 'new lists your top 5 species under Your usual, then the rest' do
        names = %w[Walleye Bluegill Crappie Perch Pike Sunfish Zander]
        catalog = names.index_with { |name| create(:fish, name: "Usual #{name}") }
        3.times { own_catch(catalog['Walleye'], at: spot, ago: 3.days) }
        2.times { own_catch(catalog['Pike'], at: spot, ago: 3.days, public: true) }
        own_catch(catalog['Crappie'], ago: 3.days, logged_via: 'bite_mode')
        %w[Perch Bluegill Sunfish].each { |name| own_catch(catalog[name], at: spot, ago: 3.days) }
        3.times { create(:catch, fish: catalog['Zander']) } # another angler's

        get new_catch_path

        usual = %w[Walleye Pike Bluegill Crappie Perch].map { |name| "Usual #{name}" }
        rest = species_rows.drop(usual.size + 2)
        expect(species_rows.first(usual.size + 2)).to eq(['## Your usual', *usual, '## All species'])
        expect(rest).to include('Usual Sunfish', 'Usual Zander')
        expect(rest).not_to include(*usual)
        expect(rest).to eq(Fish.ordered.map(&:name) - usual)
        expect(species_rows.count('Usual Walleye')).to eq(1)
      end

      it 'new shows no Your usual group when you have no catches' do
        fish
        create(:catch, fish: fish) # another angler's

        get new_catch_path

        expect(form.css('.m3-combobox__group')).to be_empty
        expect(species_rows).to eq(Fish.ordered.map(&:name))
      end

      it 'new preselects the spot of your catch from the last 12 hours' do
        back_creek
        own_catch(fish, at: spot, ago: 3.hours)
        own_catch(fish, at: back_creek, ago: 1.hour)

        get new_catch_path

        expect(response).to have_http_status(:ok)
        expect(chosen_spot_ids).to eq([back_creek.id.to_s])
        expect(prefill_line).to eq(['Spot from your last catch: Back Creek.'])
        expect(bait_value).to be_nil
      end

      it 'new preselects nothing when your newest catch is over 12 hours old' do
        own_catch(fish, at: spot, ago: 12.hours + 1.second, bait: 'Old worm')

        get new_catch_path

        expect(chosen_spot_ids).to eq([''])
        expect(prefill_line).to be_nil
        expect(bait_value).to be_nil
      end

      it 'new preselects nothing when your newest catch has no spot' do
        own_catch(fish, at: spot, ago: 3.hours, bait: 'Wacky Senko')
        own_catch(fish, at: nil, ago: 1.hour)

        get new_catch_path

        expect(chosen_spot_ids).to eq([''])
        expect(prefill_line).to be_nil
        expect(bait_value).to be_nil
      end

      it 'new preselects nothing for a spot you no longer own' do
        spot
        sold = create(:spot, users: [user, create(:user)], name: 'Sold Lease')
        own_catch(fish, at: sold, ago: 1.hour, bait: 'Lease jig')
        UserSpot.where(user: user, spot: sold).delete_all

        get new_catch_path

        expect(chosen_spot_ids).to eq([''])
        expect(prefill_line).to be_nil
        expect(response.body).not_to include('Sold Lease', 'Lease jig')
      end

      it 'an own spot_id wins over the recent spot' do
        own_catch(fish, at: back_creek, ago: 1.hour, bait: 'Creek crank')
        own_catch(fish, at: spot, ago: 5.hours, bait: 'Lake spoon')

        get new_catch_path(spot_id: spot.id)

        expect(chosen_spot_ids).to eq([spot.id.to_s])
        expect(bait_value).to eq('Lake spoon')
        expect(prefill_line).to eq(['Bait from your last catch there: Lake spoon.'])
      end

      it 'new prefills the last bait at the preselected spot' do
        own_catch(fish, at: spot, ago: 4.hours, bait: 'Older jig')
        own_catch(fish, at: spot, ago: 2.hours, bait: 'Wacky Senko')
        own_catch(fish, at: spot, ago: 1.hour, bait: nil)

        get new_catch_path

        expect(chosen_spot_ids).to eq([spot.id.to_s])
        expect(bait_value).to eq('Wacky Senko')
        expect(prefill_line).to eq(['Spot from your last catch: Secret Lake.',
                                    'Bait from your last catch there: Wacky Senko.'])
        # Every own spot's recent bait rides on the form for a spot change.
        prefill = form.at_css('form[data-controller~="catch-prefill"]')
        expect(JSON.parse(prefill['data-catch-prefill-baits-value'])).to eq(spot.id.to_s => 'Wacky Senko')
        expect(prefill['data-catch-prefill-bait-value']).to eq('Wacky Senko')
        expect(form.at_css('md-outlined-select[name="catch[spot_id]"]')['data-action'])
          .to eq('change->catch-prefill#spotChanged')
        # The "Add details" expander stays collapsed: the line is how the bait shows.
        expect(form.at_css('details.m3-catch-details')['open']).to be_nil
      end

      it 'new leaves the bait empty when the spot\'s bait is over 12 hours old' do
        own_catch(fish, at: spot, ago: 13.hours, bait: 'Stale spoon', created_at: now - 13.hours)
        own_catch(fish, at: spot, ago: 1.hour, bait: '')

        get new_catch_path

        expect(chosen_spot_ids).to eq([spot.id.to_s])
        expect(bait_value).to be_nil
        expect(prefill_line).to eq(['Spot from your last catch: Secret Lake.'])
        expect(response.body).not_to include('Stale spoon')
      end

      it 'new never prefills a bait from another angler\'s catch at a co-owned or public spot' do
        partner = create(:user)
        co_owned = create(:spot, users: [user, partner], name: 'Shared Bank')
        public_spot = create(:spot, :public, users: [partner], name: 'Town Pier')
        own_catch(fish, at: co_owned, ago: 2.hours)
        create(:catch, user: partner, fish: fish, spot: co_owned, caught_at: now - 1.minute, bait_used: 'Partner spoon')
        create(:catch, user: partner, fish: fish, spot: public_spot, caught_at: now - 1.minute, bait_used: 'Pier jig')

        get new_catch_path

        expect(chosen_spot_ids).to eq([co_owned.id.to_s])
        expect(bait_value).to be_nil
        expect(response.body).not_to include('Partner spoon', 'Pier jig', 'Town Pier')
        prefill = form.at_css('form[data-controller~="catch-prefill"]')
        expect(JSON.parse(prefill['data-catch-prefill-baits-value'])).to eq({})
      end

      it 'new escapes the prefilled spot name and bait' do
        nasty = create(:spot, users: [user], name: '<script>alert("spot")</script> & Co')
        bait = %(<img src=x onerror="alert(1)"> 'Shad' & "Rap")
        own_catch(fish, at: nasty, ago: 1.hour, bait: bait)

        get new_catch_path

        expect(response.body).not_to include('<script>alert("spot")</script>', '<img src=x')
        expect(prefill_line).to eq(["Spot from your last catch: #{nasty.name}.",
                                    "Bait from your last catch there: #{bait}."])
        expect(bait_value).to eq(bait)
        prefill = form.at_css('form[data-controller~="catch-prefill"]')
        expect(JSON.parse(prefill['data-catch-prefill-baits-value'])).to eq(nasty.id.to_s => bait)
      end

      it 'create saves a changed spot and bait as submitted' do
        back_creek
        own_catch(fish, at: spot, ago: 1.hour, bait: 'Wacky Senko')

        post catches_path, params: { catch: { fish_id: fish.id, spot_id: back_creek.id, bait_used: 'Topwater Frog',
                                              caught_at: now.strftime('%Y-%m-%dT%H:%M') } }

        saved = user.catches.order(:id).last
        expect(saved.spot).to eq(back_creek)
        expect(saved.bait_used).to eq('Topwater Frog')
      end

      it 'create saves an emptied bait and no spot as submitted' do
        own_catch(fish, at: spot, ago: 1.hour, bait: 'Wacky Senko')

        post catches_path, params: { catch: { fish_id: fish.id, spot_id: '', bait_used: '',
                                              caught_at: now.strftime('%Y-%m-%dT%H:%M') } }

        saved = user.catches.order(:id).last
        expect(saved.spot).to be_nil
        expect(saved.bait_used).to be_blank
      end

      it 'a failed create keeps the submitted spot and bait' do
        back_creek
        own_catch(fish, at: spot, ago: 1.hour, bait: 'Wacky Senko')

        post catches_path, params: { catch: { fish_id: fish.id, spot_id: back_creek.id, bait_used: 'Typed bait',
                                              caught_at: '' } }

        expect(response).to have_http_status(:unprocessable_content)
        expect(chosen_spot_ids).to eq([back_creek.id.to_s])
        expect(bait_value).to eq('Typed bait')
        expect(species_rows.first(2)).to eq(['## Your usual', fish.name])
        expect(form.at_css('[data-controller~="catch-prefill"]')).to be_nil
        expect(form.at_css('#catch_prefill_note')).to be_nil
      end

      it 'edit shows no Your usual group and no prefill line' do
        back_creek
        own_catch(fish, at: back_creek, ago: 1.hour, bait: 'Fresh bait')
        old = own_catch(fish, at: spot, ago: 3.days, bait: 'Its own bait')

        get edit_catch_path(old)

        expect(response).to have_http_status(:ok)
        expect(form.css('.m3-combobox__group')).to be_empty
        expect(species_rows).to eq(Fish.ordered.map(&:name))
        expect(chosen_spot_ids).to eq([spot.id.to_s])
        expect(bait_value).to eq('Its own bait')
        expect(form.at_css('#catch_prefill_note')).to be_nil
        expect(form.at_css('[data-controller~="catch-prefill"]')).to be_nil
      end

      it 'new is unchanged when smart_catch_form is off' do
        own_catch(fish, at: spot, ago: 1.hour, bait: 'Wacky Senko')
        flag_off

        get new_catch_path

        expect(response).to have_http_status(:ok)
        expect(chosen_spot_ids).to eq([''])
        expect(bait_value).to be_nil
        expect(form.css('.m3-combobox__group')).to be_empty
        expect(species_rows).to eq(Fish.ordered.map(&:name))
        expect(form.at_css('#catch_prefill_note')).to be_nil
        expect(form.at_css('[data-controller~="catch-prefill"]')).to be_nil
        expect(response.body).not_to include('data-catch-prefill', 'Wacky Senko')
      end

      it 'new with spot_id is unchanged when smart_catch_form is off' do
        own_catch(fish, at: spot, ago: 1.hour, bait: 'Wacky Senko')
        flag_off

        get new_catch_path(spot_id: spot.id)

        expect(chosen_spot_ids).to eq([spot.id.to_s])
        expect(bait_value).to be_nil
        expect(response.body).not_to include('data-catch-prefill')
      end

      it 'a failed create is unchanged when smart_catch_form is off' do
        own_catch(fish, at: spot, ago: 1.hour)
        flag_off

        post catches_path, params: { catch: { fish_id: fish.id, caught_at: '' } }

        expect(response).to have_http_status(:unprocessable_content)
        expect(form.css('.m3-combobox__group')).to be_empty
      end

      # S2F-101: what the server prefilled rides in top-level prefill[...]
      # fields, so the saved catch is marked kept or changed for /admin.
      describe 'the prefill marker' do
        def prefill_fields
          form.css('input[type="hidden"][name^="prefill["]').to_h { |input| [input['name'], input['value']] }
        end

        def save(catch_attrs, prefill: nil, **top)
          params = { catch: { fish_id: fish.id, caught_at: now.strftime('%Y-%m-%dT%H:%M') }.merge(catch_attrs), **top }
          params[:prefill] = prefill unless prefill.nil?
          post catches_path, params: params
        end

        # The hidden fields as the browser sends them back: prefill[...] keys.
        def submitted_prefill
          prefill_fields.transform_keys { |name| name[/\[(.+)\]/, 1] }
        end

        def saved_markers
          Catch.where(user: user).where(caught_at: now.beginning_of_minute..).order(:id).pluck(:logged_via)
        end

        it 'new carries the prefilled spot and bait in hidden prefill fields outside catch[...]' do
          own_catch(fish, at: spot, ago: 1.hour, bait: 'Wacky Senko')

          get new_catch_path

          expect(prefill_fields).to eq('prefill[spot_id]' => spot.id.to_s, 'prefill[bait]' => 'Wacky Senko')
          field = form.at_css('input[name="prefill[spot_id]"]')
          expect(field.ancestors('form').first['action']).to eq(catches_path)
        end

        it 'new carries an empty prefill bait when only the spot was prefilled' do
          own_catch(fish, at: spot, ago: 1.hour, bait: nil)

          get new_catch_path

          expect(prefill_fields).to eq('prefill[spot_id]' => spot.id.to_s, 'prefill[bait]' => '')
        end

        it 'new renders no prefill fields when nothing was prefilled, and edit never does' do
          get new_catch_path
          expect(response).to have_http_status(:ok)
          expect(prefill_fields).to be_empty

          # A spot chosen by the link, with no recent bait there: nothing prefilled.
          get new_catch_path(spot_id: spot.id)
          expect(prefill_fields).to be_empty

          record = own_catch(fish, at: spot, ago: 1.hour, bait: 'Wacky Senko')
          get edit_catch_path(record, prefill: { spot_id: spot.id, bait: 'Wacky Senko' })
          expect(response).to have_http_status(:ok)
          expect(prefill_fields).to be_empty
        end

        it 'marks a catch saved with the prefill unchanged as smart_form_kept' do
          own_catch(fish, at: spot, ago: 1.hour, bait: 'Wacky Senko')
          get new_catch_path

          save({ spot_id: spot.id, bait_used: 'Wacky Senko' }, prefill: submitted_prefill)
          expect(response).to redirect_to(catches_path)
          # Surrounding spaces in the saved bait do not count as a change.
          save({ spot_id: spot.id, bait_used: ' Wacky Senko ' }, prefill: { spot_id: spot.id, bait: 'Wacky Senko' })
          # Only a spot was prefilled, and no bait was typed.
          save({ spot_id: spot.id, bait_used: '' }, prefill: { spot_id: spot.id, bait: '' })

          expect(saved_markers).to eq(%w[smart_form_kept] * 3)
        end

        it 'marks a catch with a changed spot or bait as smart_form_changed' do
          prefilled = { spot_id: spot.id, bait: 'Wacky Senko' }
          # Another spot, keeping the bait.
          save({ spot_id: back_creek.id, bait_used: 'Wacky Senko' }, prefill: prefilled)
          # The spot switch moved the bait to the new spot's (the in-form update).
          save({ spot_id: back_creek.id, bait_used: 'Chatterbait' }, prefill: prefilled)
          # Same spot, another bait; the bait cleared; no spot at all.
          save({ spot_id: spot.id, bait_used: 'Topwater Frog' }, prefill: prefilled)
          save({ spot_id: spot.id, bait_used: '' }, prefill: prefilled)
          save({ spot_id: '', bait_used: 'Wacky Senko' }, prefill: prefilled)
          # A bait typed where only the spot was prefilled.
          save({ spot_id: spot.id, bait_used: 'Wacky Senko' }, prefill: { spot_id: spot.id, bait: '' })

          expect(response).to redirect_to(catches_path)
          expect(saved_markers).to eq(%w[smart_form_changed] * 6)
        end

        it 'keeps the prefill marker through a failed save' do
          save({ spot_id: spot.id, bait_used: 'Wacky Senko', caught_at: '' },
               prefill: { spot_id: spot.id, bait: 'Wacky Senko' })

          expect(response).to have_http_status(:unprocessable_content)
          expect(prefill_fields).to eq('prefill[spot_id]' => spot.id.to_s, 'prefill[bait]' => 'Wacky Senko')

          save({ spot_id: spot.id, bait_used: 'Wacky Senko' }, prefill: submitted_prefill)

          expect(response).to redirect_to(catches_path)
          expect(saved_markers).to eq(%w[smart_form_kept])
        end

        it 'a failed save without prefill fields renders none' do
          own_catch(fish, at: spot, ago: 1.hour, bait: 'Wacky Senko')

          save({ spot_id: spot.id, bait_used: 'Wacky Senko', caught_at: '' })

          expect(response).to have_http_status(:unprocessable_content)
          expect(prefill_fields).to be_empty
        end

        it 'leaves logged_via nil when nothing was prefilled' do
          get new_catch_path
          expect(prefill_fields).to be_empty

          save({ spot_id: spot.id, bait_used: 'Wacky Senko' })

          expect(response).to redirect_to(catches_path)
          expect(saved_markers).to eq([nil])
        end

        it 'spot_patterns wins over the prefill marker' do
          save({ spot_id: spot.id, bait_used: 'Wacky Senko' },
               prefill: { spot_id: spot.id, bait: 'Wacky Senko' }, from: 'spot_patterns')

          expect(saved_markers).to eq(%w[spot_patterns])
        end

        it 'a logged_via inside catch[...] is still ignored next to prefill fields' do
          save({ spot_id: spot.id, bait_used: 'Wacky Senko', logged_via: 'bite_mode' },
               prefill: { spot_id: spot.id, bait: 'Wacky Senko' })

          expect(saved_markers).to eq(%w[smart_form_kept])
        end

        it 'ignores prefill fields when smart_catch_form is off' do
          own_catch(fish, at: spot, ago: 1.hour, bait: 'Wacky Senko')
          flag_off

          get new_catch_path
          expect(prefill_fields).to be_empty

          save({ spot_id: spot.id, bait_used: 'Wacky Senko' }, prefill: { spot_id: spot.id, bait: 'Wacky Senko' })
          expect(response).to redirect_to(catches_path)
          save({ spot_id: spot.id, caught_at: '' }, prefill: { spot_id: spot.id, bait: 'Wacky Senko' })
          expect(response).to have_http_status(:unprocessable_content)
          expect(prefill_fields).to be_empty

          expect(saved_markers).to eq([nil])
        end

        it 'ignores a malformed prefill param without an error' do
          malformed = ['junk', %w[1 2], { spot_id: spot.id }, { bait: 'Wacky Senko' },
                       { spot_id: [spot.id], bait: 'x' }]
          malformed.each do |bad|
            save({ spot_id: spot.id, bait_used: 'Wacky Senko' }, prefill: bad)
            expect(response).to redirect_to(catches_path)
          end
          save({ spot_id: spot.id, caught_at: '' }, prefill: 'junk')
          expect(response).to have_http_status(:unprocessable_content)
          expect(prefill_fields).to be_empty

          expect(saved_markers).to eq([nil] * 5)
        end

        it 'update never sets logged_via from prefill fields' do
          form_catch = own_catch(fish, at: spot, ago: 2.hours)
          bite_catch = own_catch(fish, at: spot, ago: 3.hours, logged_via: 'bite_mode')

          [form_catch, bite_catch].each do |record|
            patch catch_path(record), params: { prefill: { spot_id: spot.id, bait: 'Wacky Senko' },
                                                catch: { notes: 'edited', bait_used: 'Other' } }
            expect(response).to redirect_to(catches_path)
          end

          expect(form_catch.reload).to have_attributes(notes: 'edited', logged_via: nil)
          expect(bite_catch.reload).to have_attributes(notes: 'edited', logged_via: 'bite_mode')
        end
      end

      it 'new runs a fixed number of queries however many spots and catches you have' do
        count_queries = lambda do
          count = 0
          counter = lambda do |_name, _start, _finish, _id, payload|
            count += 1 unless payload[:cached] || %w[SCHEMA TRANSACTION].include?(payload[:name])
          end
          ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { get new_catch_path }
          expect(response).to have_http_status(:ok)
          count
        end

        own_catch(fish, at: spot, ago: 1.hour, bait: 'Bait 0')
        one = count_queries.call

        29.times do |index|
          place = create(:spot, users: [user], name: "Spot #{index}")
          own_catch(create(:fish, name: "Species #{index}"), at: place, ago: (index + 2).hours, bait: "Bait #{index}")
        end
        thirty = count_queries.call

        expect(thirty).to eq(one)
      end
    end

    describe 'GET /catches/:id/edit' do
      it 'renders the edit form for an owned catch' do
        catch = create(:catch, user: user, fish: fish, spot: spot)
        get edit_catch_path(catch)
        expect(response).to have_http_status(:ok)
      end

      # S2F-210 (delete_confirm): Delete catch asks first; with the flag off the link is as before.
      describe 'the Delete catch link' do
        let(:catch) { create(:catch, user: user, fish: fish, spot: spot) }
        let(:delete_link) { response.parsed_body.at_css(%(a[href="#{catch_path(catch)}"][data-turbo-method="delete"])) }

        it 'asks "Delete this catch?" before deleting with delete_confirm on' do
          get edit_catch_path(catch)

          expect(delete_link.text).to include('Delete catch')
          expect(delete_link['data-turbo-confirm']).to eq("Delete this catch? This can't be undone.")
        end

        it 'renders without a confirm, as before, with delete_confirm off' do
          allow(FeatureFlag).to receive(:enabled?).and_call_original
          allow(FeatureFlag).to receive(:enabled?).with(:delete_confirm, anything).and_return(false)

          get edit_catch_path(catch)

          expect(delete_link.text).to include('Delete catch')
          expect(delete_link.attributes.keys).to contain_exactly('href', 'class', 'data-turbo-method')
        end
      end
    end

    describe 'POST /catches' do
      let(:valid_params) do
        { catch: { fish_id: fish.id, spot_id: spot.id, weight: '3.2', length: '15',
                   bait_used: 'Crankbait', caught_at: 1.day.ago.strftime('%Y-%m-%dT%H:%M') } }
      end

      it 'logs a catch and redirects to the index' do
        expect { post catches_path, params: valid_params }.to change(user.catches, :count).by(1)
        expect(response).to redirect_to(catches_path)
      end

      it 'ignores a logged_via param on create' do
        expect do
          post catches_path, params: { catch: valid_params[:catch].merge(logged_via: 'bite_mode') }
        end.to change(user.catches, :count).by(1)
        expect(user.catches.sole.logged_via).to be_nil
      end

      # S2F-062: the panel's "Log a catch here" link adds a top-level
      # from=spot_patterns, carried by a hidden field and set by the server.
      describe 'from the spot patterns link' do
        def from_field
          response.parsed_body.css('input[type="hidden"][name="from"]')
        end

        def flag_off!
          allow(FeatureFlag).to receive(:enabled?).and_call_original
          allow(FeatureFlag).to receive(:enabled?).with(:spot_patterns, anything).and_return(false)
        end

        it 'new carries from=spot_patterns in a hidden field outside catch[...]' do
          get new_catch_path(spot_id: spot.id, from: 'spot_patterns')

          expect(response).to have_http_status(:ok)
          expect(from_field.pluck('value')).to eq(['spot_patterns'])
          expect(from_field.first.ancestors('form').first['action']).to eq(catches_path)
        end

        it 'new renders no from field without from, with another from, or with spot_patterns off' do
          get new_catch_path(spot_id: spot.id)
          expect(from_field).to be_empty

          get new_catch_path(spot_id: spot.id, from: 'spots_list')
          expect(from_field).to be_empty

          flag_off!
          get new_catch_path(spot_id: spot.id, from: 'spot_patterns')
          expect(from_field).to be_empty
        end

        it 'marks a catch from the spot patterns link as logged via spot_patterns' do
          expect do
            post catches_path, params: valid_params.merge(from: 'spot_patterns')
          end.to change(user.catches, :count).by(1)

          expect(response).to redirect_to(catches_path)
          expect(user.catches.sole.logged_via).to eq('spot_patterns')
        end

        it 'marks it whatever spot is finally chosen, or none' do
          other = create(:spot, users: [user])
          post catches_path, params: { from: 'spot_patterns',
                                       catch: valid_params[:catch].merge(spot_id: other.id) }
          post catches_path, params: { from: 'spot_patterns', catch: valid_params[:catch].merge(spot_id: '') }

          expect(user.catches.order(:id).pluck(:spot_id, :logged_via))
            .to eq([[other.id, 'spot_patterns'], [nil, 'spot_patterns']])
        end

        it 'keeps the marker through a failed save' do
          post catches_path, params: { from: 'spot_patterns', catch: valid_params[:catch].merge(caught_at: '') }

          expect(response).to have_http_status(:unprocessable_content)
          expect(from_field.pluck('value')).to eq(['spot_patterns'])

          post catches_path, params: valid_params.merge(from: from_field.first['value'])

          expect(response).to redirect_to(catches_path)
          # Not user.catches: the signed-in user object still holds the failed build.
          expect(Catch.where(user: user).sole.logged_via).to eq('spot_patterns')
        end

        it 'a failed save of a plain form catch renders no from field' do
          post catches_path, params: { catch: valid_params[:catch].merge(caught_at: '') }

          expect(response).to have_http_status(:unprocessable_content)
          expect(from_field).to be_empty
        end

        it 'ignores an unknown from value' do
          ['spots_list', 'bite_mode', 'SPOT_PATTERNS', '', %w[spot_patterns]].each do |from|
            post catches_path, params: valid_params.merge(from: from)
          end
          post catches_path, params: valid_params

          expect(user.catches.pluck(:logged_via)).to eq([nil] * 6)
        end

        it 'ignores from when spot_patterns is off' do
          flag_off!

          post catches_path, params: valid_params.merge(from: 'spot_patterns')

          expect(user.catches.sole.logged_via).to be_nil
        end

        it 'a logged_via inside catch[...] is still ignored next to from' do
          post catches_path, params: { from: 'spot_patterns',
                                       catch: valid_params[:catch].merge(logged_via: 'bite_mode') }

          expect(user.catches.sole.logged_via).to eq('spot_patterns')
        end

        it 'update never sets logged_via from from' do
          form_catch = create(:catch, user: user, fish: fish, spot: spot)
          bite_catch = create(:catch, user: user, fish: fish, spot: spot, logged_via: 'bite_mode')

          [form_catch, bite_catch].each do |record|
            patch catch_path(record), params: { from: 'spot_patterns', catch: { notes: 'edited' } }
            expect(response).to redirect_to(catches_path)
          end

          expect(form_catch.reload).to have_attributes(notes: 'edited', logged_via: nil)
          expect(bite_catch.reload).to have_attributes(notes: 'edited', logged_via: 'bite_mode')
        end

        it 'edit renders no from field even when asked' do
          record = create(:catch, user: user, fish: fish, spot: spot)

          get edit_catch_path(record, from: 'spot_patterns')

          expect(response).to have_http_status(:ok)
          expect(from_field).to be_empty
        end
      end

      # S2F-241: the season page's log buttons open the form at its second address, which
      # adds a top-level from=season_review.
      describe 'from the season page' do
        include ActiveSupport::Testing::TimeHelpers

        def from_field
          response.parsed_body.css('input[type="hidden"][name="from"]')
        end

        def flag_off!(flag)
          allow(FeatureFlag).to receive(:enabled?).and_call_original
          allow(FeatureFlag).to receive(:enabled?).with(flag, anything).and_return(false)
        end

        # The page as the angler gets it, without the marker and what differs on every request or names the address.
        def plain_page
          page = response.parsed_body
          page.css('input[name="from"], input[name="authenticity_token"], meta[name^="csp"], meta[name^="csrf"], ' \
                   'link[rel="canonical"], meta[property="og:url"]').remove
          page.to_html.gsub(/ nonce="[^"]*"/, '').lines.map(&:strip).compact_blank
        end

        it 'marks a catch logged from the season page' do
          get '/logbook/catches/new'
          expect(response).to have_http_status(:ok)
          expect(from_field.pluck('value')).to eq(['season_review'])
          expect(from_field.first.ancestors('form').first['action']).to eq(catches_path)

          post catches_path, params: valid_params.merge(from: from_field.first['value'])

          expect(response).to redirect_to(catches_path)
          # Not user.catches here and below: the signed-in user object still holds the form's build.
          expect(Catch.where(user: user).sole.logged_via).to eq('season_review')
        end

        it 'keeps the marker through a failed save' do
          post catches_path, params: { from: 'season_review', catch: valid_params[:catch].merge(caught_at: '') }
          expect(response).to have_http_status(:unprocessable_content)
          expect(from_field.pluck('value')).to eq(['season_review'])

          post catches_path, params: valid_params.merge(from: from_field.first['value'])

          expect(response).to redirect_to(catches_path)
          expect(Catch.where(user: user).sole.logged_via).to eq('season_review')
        end

        it "the season page's form opens unmarked with season_review off" do
          flag_off!(:season_review)
          get '/logbook/catches/new'

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body.css("form[action='#{catches_path}']").size).to eq(1)
          expect(from_field).to be_empty
        end

        it "the season page's address decides the marker, not the query" do
          queries = %w[from=spot_patterns from=nonsense from= from[]=spot_patterns]
          queries.each do |query|
            get "/logbook/catches/new?#{query}"
            expect(from_field.pluck('value')).to eq(['season_review']), query
          end

          flag_off!(:season_review)
          queries.each do |query|
            get "/logbook/catches/new?#{query}"
            expect(response).to have_http_status(:ok)
            expect(from_field).to be_empty, query
          end
        end

        # The offline queue, the phone's time zone, the active tab and the missing Mark Spot button with it.
        it "the season page's form is the plain form but for the marker, on the web and in the iPhone app" do
          freeze_time
          [{}, { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }].each do |headers|
            plain, season = [new_catch_path, '/logbook/catches/new'].map do |address|
              get(address, headers:)
              expect(response).to have_http_status(:ok)
              plain_page
            end

            expect(season).to eq(plain)
            expect(season.join).to include('offline-catch-form')
            expect(season.join).not_to include('mark-spot')
          end
        end

        it 'ignores from=season_review with season_review off' do
          flag_off!(:season_review)
          get new_catch_path(from: 'season_review')
          expect(from_field).to be_empty

          post catches_path, params: valid_params.merge(from: 'season_review')
          expect(Catch.where(user: user).sole.logged_via).to be_nil
        end

        it 'each link goes by its own flag' do
          flag_off!(:spot_patterns)
          %w[spot_patterns season_review].each { |from| post catches_path, params: valid_params.merge(from: from) }
          expect(user.catches.order(:id).pluck(:logged_via)).to eq([nil, 'season_review'])

          flag_off!(:season_review)
          post catches_path, params: valid_params.merge(from: 'spot_patterns')
          expect(user.catches.order(:id).last.logged_via).to eq('spot_patterns')
        end

        # smart_catch_form is a flag and smart_form_kept a marker, but neither is a link.
        it 'ignores an unknown from' do
          unknown = ['smart_catch_form', 'smart_form_kept', 'SEASON_REVIEW', 'season_review ', '',
                     %w[season_review], { season_review: '1' }]
          unknown.each do |from|
            get new_catch_path(from: from)
            expect(from_field).to be_empty
            post catches_path, params: valid_params.merge(from: from)
          end

          expect(Catch.where(user: user).pluck(:logged_via)).to eq([nil] * unknown.size)
        end

        it 'wins over the prefill marker' do
          post catches_path, params: valid_params.merge(from: 'season_review', prefill: { spot_id: '', bait: '' })

          expect(user.catches.sole.logged_via).to eq('season_review')
        end

        it 'editing never changes the marker' do
          season = create(:catch, user: user, fish: fish, spot: spot, logged_via: 'season_review')
          plain = create(:catch, user: user, fish: fish, spot: spot)
          get edit_catch_path(plain, from: 'season_review')
          expect(from_field).to be_empty

          patch catch_path(plain), params: { from: 'season_review', catch: { notes: 'edited' } }
          patch catch_path(season), params: { from: 'spot_patterns', catch: { notes: 'edited' } }

          expect(plain.reload).to have_attributes(notes: 'edited', logged_via: nil)
          expect(season.reload).to have_attributes(notes: 'edited', logged_via: 'season_review')
        end
      end

      # S2F-251: the Your baits page's log button opens the form at its own address, which
      # adds a top-level from=my_baits.
      describe 'from the baits page' do
        include ActiveSupport::Testing::TimeHelpers

        around { |example| travel_to(Time.utc(2026, 11, 15, 12)) { example.run } }

        def from_field
          response.parsed_body.css('input[type="hidden"][name="from"]')
        end

        def flag_off!(flag)
          allow(FeatureFlag).to receive(:enabled?).and_call_original
          allow(FeatureFlag).to receive(:enabled?).with(flag, anything).and_return(false)
        end

        # The page as the angler gets it, without the marker and what differs on every request or names the address.
        def plain_page
          page = response.parsed_body
          page.css('input[name="from"], input[name="authenticity_token"], meta[name^="csp"], meta[name^="csrf"], ' \
                   'link[rel="canonical"], meta[property="og:url"]').remove
          page.to_html.gsub(/ nonce="[^"]*"/, '').lines.map(&:strip).compact_blank
        end

        it 'marks a catch logged from the baits page' do
          get my_baits_path
          get response.parsed_body.at_css('#my_baits a.m3-btn--filled')['href']
          expect(response).to have_http_status(:ok)
          expect(from_field.pluck('value')).to eq(['my_baits'])
          expect(from_field.first.ancestors('form').first['action']).to eq(catches_path)

          post catches_path, params: valid_params.merge(from: from_field.first['value'])

          expect(response).to redirect_to(catches_path)
          expect(Catch.where(user: user).sole.logged_via).to eq('my_baits')
        end

        it 'keeps the baits marker through a failed save' do
          post catches_path, params: { from: 'my_baits', catch: valid_params[:catch].merge(caught_at: '') }
          expect(response).to have_http_status(:unprocessable_content)
          expect(from_field.pluck('value')).to eq(['my_baits'])

          post catches_path, params: valid_params.merge(from: from_field.first['value'])

          expect(response).to redirect_to(catches_path)
          expect(Catch.where(user: user).sole.logged_via).to eq('my_baits')
        end

        it 'ignores from=my_baits with my_baits off' do
          flag_off!(:my_baits)
          ['/logbook/baits/catches/new', new_catch_path(from: 'my_baits')].each do |address|
            get address
            expect(response).to have_http_status(:ok)
            expect(response.parsed_body.css("form[action='#{catches_path}']").size).to eq(1)
            expect(from_field).to be_empty, address
          end

          post catches_path, params: valid_params.merge(from: 'my_baits')
          expect(Catch.where(user: user).sole.logged_via).to be_nil
        end

        it 'goes by its own flag, as the other links do' do
          flag_off!(:my_baits)
          %w[my_baits season_review spot_patterns].each do |from|
            post catches_path, params: valid_params.merge(from: from)
          end
          expect(Catch.where(user: user).order(:id).pluck(:logged_via)).to eq([nil, 'season_review', 'spot_patterns'])

          flag_off!(:season_review)
          post catches_path, params: valid_params.merge(from: 'my_baits')
          expect(Catch.where(user: user).order(:id).last.logged_via).to eq('my_baits')
        end

        it "the baits page's address decides the marker, not the query" do
          %w[from=season_review from=nonsense from= from[]=spot_patterns].each do |query|
            get "/logbook/baits/catches/new?#{query}"
            expect(from_field.pluck('value')).to eq(['my_baits']), query
          end
        end

        it "the baits page's form is the plain form but for the marker, on the web and in the iPhone app" do
          [{}, { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }].each do |headers|
            plain, baits = [new_catch_path, '/logbook/baits/catches/new'].map do |address|
              get(address, headers:)
              expect(response).to have_http_status(:ok)
              plain_page
            end

            expect(baits).to eq(plain)
            expect(baits.join).to include('offline-catch-form')
          end
        end
      end

      it 'logs the catch spot-less rather than at a spot the user does not own' do
        others_spot = create(:spot, users: [create(:user)])

        expect do
          post catches_path, params: { catch: { fish_id: fish.id, spot_id: others_spot.id,
                                                caught_at: 1.day.ago.strftime('%Y-%m-%dT%H:%M') } }
        end.to change(user.catches, :count).by(1)
        expect(user.catches.last.spot).to be_nil
      end

      it 'logs a catch with no spot when spot_id is omitted' do
        expect do
          post catches_path, params: { catch: { fish_id: fish.id,
                                                caught_at: 1.day.ago.strftime('%Y-%m-%dT%H:%M') } }
        end.to change(user.catches, :count).by(1)
        expect(user.catches.last.spot).to be_nil
        expect(response).to redirect_to(catches_path)
      end

      it 'logs a catch with no spot when spot_id is blank' do
        expect do
          post catches_path, params: { catch: { fish_id: fish.id, spot_id: '',
                                                caught_at: 1.day.ago.strftime('%Y-%m-%dT%H:%M') } }
        end.to change(user.catches, :count).by(1)
        expect(user.catches.last.spot).to be_nil
      end

      it 'rejects a catch without a caught_at' do
        post catches_path, params: { catch: { fish_id: fish.id, spot_id: spot.id, caught_at: '' } }
        expect(response).to have_http_status(:unprocessable_content)
      end

      it 'stores the client_uuid the form carries, and a repeat logs nothing and changes nothing' do
        named = valid_params.merge(client_uuid: '0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11')

        expect { post catches_path, params: named }.to change(user.catches, :count).by(1)
        expect(user.catches.sole.client_uuid).to eq(named[:client_uuid])

        expect { post catches_path, params: named.deep_merge(catch: { weight: '9' }) }.not_to change(Catch, :count)
        expect(response).to redirect_to(catches_path)
        expect(flash[:notice]).to eq('This catch was already saved. Open it to make changes.')
        expect(user.catches.sole.weight).to eq(3.2)
      end

      it 'logs both of two identical forms that carry no client_uuid' do
        expect { 2.times { post catches_path, params: valid_params } }.to change(user.catches, :count).by(2)
        expect(user.catches.pluck(:client_uuid)).to eq([nil, nil])
      end

      it 'enqueues photo moderation when a catch is logged with a photo', :photo_moderation do
        params = valid_params.deep_merge(catch: { photo: fixture_file_upload('sample.png', 'image/png') })

        post catches_path, params: params

        expect(ModeratePhotoJob).to have_been_enqueued.with('Catch', user.catches.last.id, 'photo')
      end

      it 'does not enqueue photo moderation for a photoless catch', :photo_moderation do
        post catches_path, params: valid_params
        expect(ModeratePhotoJob).not_to have_been_enqueued
      end
    end

    describe 'PATCH /catches/:id' do
      # A browser sends nothing for an unticked box, so without a "0" before it
      # an angler could never take a shared catch back (S2F-160).
      it 'turns a shared catch private when the box is unticked on the edit form' do
        record = create(:catch, :public, user: user)
        get edit_catch_path(record)
        fields = response.parsed_body.css('form [name="catch[public]"]')
        expect(fields.map(&:name)).to eq(%w[input md-checkbox])
        expect(fields.last.key?('checked')).to be(true)

        # What the form sends with the box unticked: every other field of that name.
        patch catch_path(record), params: { catch: { public: fields.first['value'], notes: 'Mine again' } }

        expect(record.reload).to have_attributes(public: false, notes: 'Mine again')
      end

      it 'updates the catch' do
        catch = create(:catch, user: user, fish: fish, spot: spot, notes: 'old')
        patch catch_path(catch), params: { catch: { notes: 'new notes' } }

        expect(response).to redirect_to(catches_path)
        expect(catch.reload.notes).to eq('new notes')
      end

      # S2F-230: the form shows "When?" in the zone the catch was logged in, to
      # the minute. All the rules are in catch_local_time_spec.rb.
      describe 'on a catch with a time zone' do
        include ActiveSupport::Testing::TimeHelpers

        # December 19, 7:15:40 PM in Los Angeles.
        let(:caught_at) { Time.utc(2026, 12, 20, 3, 15, 40) }
        let(:record) { create(:catch, user: user, fish: fish, caught_at:, caught_at_zone: 'America/Los_Angeles') }

        around { |example| travel_to(Time.utc(2026, 12, 21, 12)) { example.run } }

        it 'saves another field and leaves the time to the second when "When?" is sent as shown' do
          get edit_catch_path(record)
          shown = response.parsed_body.at_css('[name="catch[caught_at]"]')['value']
          expect(shown).to eq('2026-12-19T19:15')

          patch catch_path(record), params: { catch: { caught_at: shown, notes: 'Under the dock' } }

          expect(response).to redirect_to(catches_path)
          expect(record.reload).to have_attributes(notes: 'Under the dock', caught_at:)
        end

        it 'reads a changed "When?" in the zone of the catch' do
          patch catch_path(record), params: { catch: { caught_at: '2026-12-19T19:16' } }

          expect(response).to redirect_to(catches_path)
          expect(record.reload).to have_attributes(caught_at: Time.utc(2026, 12, 20, 3, 16),
                                                   caught_at_zone: 'America/Los_Angeles')
        end
      end

      it 'does not update another angler\'s catch' do
        catch = create(:catch, user: create(:user), notes: 'original')
        patch catch_path(catch), params: { catch: { notes: 'hijack' } }

        expect(response).to redirect_to(spots_path)
        expect(catch.reload.notes).to eq('original')
      end

      it 'clears the spot when spot_id is blanked' do
        catch = create(:catch, user: user, fish: fish, spot: spot)
        patch catch_path(catch), params: { catch: { spot_id: '' } }

        expect(response).to redirect_to(catches_path)
        expect(catch.reload.spot).to be_nil
      end

      # S2F-040 QA: the form can neither clear nor forge the bite-mode marker.
      it 'keeps logged_via on a bite-mode catch edited through the form' do
        catch = create(:catch, user: user, fish: fish, spot: spot, logged_via: 'bite_mode')
        patch catch_path(catch), params: { catch: { notes: 'edited', logged_via: '' } }

        expect(response).to redirect_to(catches_path)
        expect(catch.reload).to have_attributes(notes: 'edited', logged_via: 'bite_mode')
      end

      it 'ignores a logged_via param on update of a form catch' do
        catch = create(:catch, user: user, fish: fish, spot: spot)
        patch catch_path(catch), params: { catch: { notes: 'edited', logged_via: 'bite_mode' } }

        expect(response).to redirect_to(catches_path)
        expect(catch.reload).to have_attributes(notes: 'edited', logged_via: nil)
      end
    end

    describe 'DELETE /catches/:id' do
      it 'destroys the catch' do
        catch = create(:catch, user: user, fish: fish, spot: spot)
        expect { delete catch_path(catch) }.to change(Catch, :count).by(-1)
      end

      # S2F-130: the web delete runs from the Edit form inside the logbook
      # card's frame and is answered by destroy.turbo_stream.erb.
      it "as a turbo stream removes the catch's card and shows the deleted flash" do
        catch = create(:catch, user: user, fish: fish, spot: spot)

        delete catch_path(catch), headers: { 'Accept' => 'text/vnd.turbo-stream.html' }

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq('text/vnd.turbo-stream.html')
        expect(response.body).to include(%(<turbo-stream action="remove" target="catch_#{catch.id}">))
        expect(response.body).to include('<turbo-stream action="prepend" target="flash">')
        expect(response.body).to include('Catch was successfully deleted.')
        expect(Catch.exists?(catch.id)).to be(false)
      end

      it "refuses to delete another angler's private catch" do
        other = create(:catch, user: create(:user), fish: fish)

        expect { delete catch_path(other) }.not_to change(Catch, :count)
        expect(response).to redirect_to(spots_path)
        expect(flash[:alert]).to eq('Record not found')
      end

      # S2F-205: every rule is in catch_client_uuid_spec.rb.
      describe 'when the form that logged the catch is sent again' do
        include ActiveSupport::Testing::TimeHelpers

        around { |example| travel_to(Time.zone.local(2026, 12, 21, 12, 0, 0)) { example.run } }

        it 'logs nothing and says the catch was deleted' do
          form = { client_uuid: '0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11',
                   catch: { fish_id: fish.id, spot_id: spot.id, caught_at: '2026-12-21T09:00' } }
          post catches_path, params: form
          expect(flash[:notice]).to eq('Catch was successfully logged.')
          delete catch_path(user.catches.sole)

          expect { post catches_path, params: form }.not_to change(Catch, :count).from(0)

          expect(response).to redirect_to(catches_path)
          follow_redirect!
          expect(response.parsed_body.at_css('.m3-snackbar').text)
            .to include('This catch was deleted, so it was not logged again. To log it, start a new catch.')
        end
      end
    end

    # S2F-150 (flag personal_bests): the PB chip on the owner's own cards and
    # the "New personal best" line on save.
    # S2F-166: the form sends a "0" before the share box, so only a box the
    # angler touched may change who sees a catch.
    describe 'who sees a catch after a save' do
      include ActiveSupport::Testing::TimeHelpers

      around { |example| travel_to(Time.zone.local(2026, 12, 21, 12, 0, 0)) { example.run } }

      # What a browser sends for the share box: hidden fields always, the box
      # only when ticked, both in page order (the last value wins).
      def share_pairs(ticked:)
        fields = response.parsed_body.css('form [name="catch[public]"]')
        expect(fields.last.to_html).to start_with('<md-checkbox').and(satisfy { |html| html.exclude?('checked') })
        fields.select { |field| field.name == 'input' || ticked }.map { |field| ['catch[public]', field['value']] }
      end

      def log_from_new_form(ticked:)
        get new_catch_path
        details = [['catch[fish_id]', fish.id], ['catch[caught_at]', '2026-12-20T08:00']]
        post catches_path, params: URI.encode_www_form(share_pairs(ticked: ticked) + details)
      end

      it 'logs a private catch when the share box is left unticked' do
        expect { log_from_new_form(ticked: false) }.to change(user.catches, :count).by(1)
        expect(Catch.where(user: user).sole.public).to be(false)
      end

      it 'shares a catch when the box is ticked' do
        expect { log_from_new_form(ticked: true) }.to change(user.catches, :count).by(1)
        expect(Catch.where(user: user).sole.public).to be(true)
      end

      it 'keeps a shared catch shared when an update sends no public value' do
        record = create(:catch, :public, user: user, fish: fish, spot: spot)
        patch catch_path(record), params: { catch: { notes: 'Only the notes' } }

        expect(response).to redirect_to(catches_path)
        expect(record.reload).to have_attributes(public: true, notes: 'Only the notes')
      end
    end

    describe 'personal bests' do
      include ActiveSupport::Testing::TimeHelpers

      let(:crappie) { create(:fish, name: 'Black Crappie') }
      let(:turbo_stream) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }

      around { |example| travel_to(Time.zone.local(2026, 12, 21, 12, 0, 0)) { example.run } }

      # attrs may name another user: or fish:.
      def log(length: nil, weight: nil, at: 1.day.ago, **attrs)
        create(:catch, user: user, fish: crappie, spot: nil, length: length, weight: weight, caught_at: at, **attrs)
      end

      def catch_form(length: nil, weight: nil, fish: crappie)
        { catch: { fish_id: fish.id, length: length.to_s, weight: weight.to_s,
                   caught_at: 1.hour.ago.strftime('%Y-%m-%dT%H:%M') } }
      end

      # Turbo stream bodies come back as a String from parsed_body.
      def page
        Nokogiri::HTML(response.parsed_body.to_s)
      end

      def chips
        page.css('[aria-label^="Personal best"]')
      end

      def chip_frame_ids
        chips.map { |chip| chip.ancestors('turbo-frame').first['id'] }
      end

      def flag_off!
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:personal_bests, anything).and_return(false)
      end

      def stream_replacements
        page.css('turbo-stream[action="replace"]').pluck('target')
      end

      describe 'POST /catches' do
        it 'POST /catches announces a new personal best with the old value and month' do
          log(length: 12, at: Time.zone.local(2026, 3, 14))
          log(length: 9)

          post catches_path, params: catch_form(length: 15)

          expect(response).to redirect_to(catches_path)
          expect(flash[:notice])
            .to eq('Catch was successfully logged. New personal best Black Crappie: 15 in (was 12 in, March 2026).')
        end

        it 'POST /catches announces a weight record when no catch of the species has a length' do
          log(weight: 2, at: Time.zone.local(2025, 11, 2))

          post catches_path, params: catch_form(weight: 2.4)

          expect(flash[:notice]).to end_with('New personal best Black Crappie: 2.4 lb (was 2 lb, November 2025).')
        end

        it 'POST /catches announces a tie' do
          log(length: 15)

          post catches_path, params: catch_form(length: 15)

          expect(flash[:notice]).to eq('Catch was successfully logged. Ties your personal best Black Crappie: 15 in.')
        end

        it 'POST /catches says nothing for a smaller catch, a catch without a size ' \
           'or the first measured catch of a species' do
          post catches_path, params: catch_form(length: 12)
          expect(flash[:notice]).to eq('Catch was successfully logged.')

          post catches_path, params: catch_form(length: 10)
          expect(flash[:notice]).to eq('Catch was successfully logged.')

          post catches_path, params: catch_form
          expect(flash[:notice]).to eq('Catch was successfully logged.')
        end

        it "POST /catches ignores another angler's bigger and smaller catches" do
          log(length: 30, user: create(:user))
          log(length: 5, user: create(:user))

          post catches_path, params: catch_form(length: 12)

          expect(flash[:notice]).to eq('Catch was successfully logged.')
        end

        it 'POST /catches with personal_bests off adds no personal best line' do
          flag_off!
          log(length: 12)

          post catches_path, params: catch_form(length: 15)
          expect(flash[:notice]).to eq('Catch was successfully logged.')

          post catches_path, params: catch_form(length: 20), headers: turbo_stream
          expect(response.body).not_to include('personal best')
          expect(stream_replacements).to be_empty
          expect(chips).to be_empty
        end

        it 'POST /catches (turbo_stream) replaces the previous PB card' do
          log(length: 9)
          previous = log(length: 12)

          post catches_path, params: catch_form(length: 15), headers: turbo_stream

          created = user.catches.order(:id).last
          expect(response.media_type).to eq('text/vnd.turbo-stream.html')
          expect(response.body).to include('New personal best Black Crappie: 15 in')
          expect(stream_replacements).to eq(["catch_#{previous.id}"])
          replaced = page.at_css(%(turbo-stream[target="catch_#{previous.id}"]))
          expect(replaced.to_html).not_to include('Personal best')
          expect(chip_frame_ids).to eq(["catch_#{created.id}"])
          expect(chips.first['aria-label']).to eq('Personal best Black Crappie')
        end

        it 'POST /catches (turbo_stream) gives the first catch its chip when a smaller second one arrives' do
          first = log(length: 12)

          post catches_path, params: catch_form(length: 10), headers: turbo_stream

          expect(stream_replacements).to eq(["catch_#{first.id}"])
          expect(chip_frame_ids).to eq(["catch_#{first.id}"])
        end

        it 'a failed save announces nothing' do
          log(length: 12)

          post catches_path, params: { catch: catch_form(length: 15)[:catch].merge(caught_at: '') }

          expect(response).to have_http_status(:unprocessable_content)
          expect(response.body).not_to include('personal best')
        end
      end

      describe 'PATCH /catches/:id' do
        it 'PATCH /catches/:id announces a catch edited up to a personal best' do
          log(length: 12, at: Time.zone.local(2026, 6, 1))
          small = log(length: 10)

          patch catch_path(small), params: { catch: { length: '16' } }

          expect(flash[:notice])
            .to eq('Catch was successfully updated. New personal best Black Crappie: 16 in (was 12 in, June 2026).')
        end

        it 'PATCH /catches/:id announces a catch edited up to a tie' do
          log(length: 12, at: 2.days.ago)
          small = log(length: 10, at: 1.day.ago)

          patch catch_path(small), params: { catch: { length: '12' } }

          expect(flash[:notice]).to eq('Catch was successfully updated. Ties your personal best Black Crappie: 12 in.')
        end

        it 'PATCH /catches/:id editing the PB and keeping it the winner says nothing' do
          log(length: 12)
          best = log(length: 15)

          patch catch_path(best), params: { catch: { length: '18', notes: 'bigger than I thought' } }

          expect(flash[:notice]).to eq('Catch was successfully updated.')
        end

        it 'PATCH /catches/:id editing the PB down moves the chip to the runner-up' do
          runner_up = log(length: 12)
          best = log(length: 15)

          patch catch_path(best), params: { catch: { length: '10' } }, headers: turbo_stream

          expect(response.body).not_to include('personal best')
          expect(stream_replacements).to contain_exactly("catch_#{best.id}", "catch_#{runner_up.id}")
          expect(chip_frame_ids).to eq(["catch_#{runner_up.id}"])
        end

        it 'PATCH /catches/:id (turbo_stream) replaces the runner-up card when the PB is edited down' do
          runner_up = log(length: 12)
          best = log(length: 15)

          patch catch_path(best), params: { catch: { length: '10' } }, headers: turbo_stream

          runner_stream = page.at_css(%(turbo-stream[action="replace"][target="catch_#{runner_up.id}"]))
          expect(runner_stream.to_html).to include('aria-label="Personal best Black Crappie"')
        end

        it 'PATCH /catches/:id removing the PB sizes or changing its species ' \
           'gives the runner-up the chip, with no line' do
          runner_up = log(length: 12)
          best = log(length: 15)

          patch catch_path(best), params: { catch: { length: '', weight: '' } }, headers: turbo_stream
          expect(response.body).not_to include('personal best')
          expect(chip_frame_ids).to eq([])
          expect(stream_replacements).to contain_exactly("catch_#{best.id}")

          best.reload.update!(length: 15)
          log(length: 11)
          patch catch_path(best), params: { catch: { fish_id: fish.id } }, headers: turbo_stream
          expect(response.body).not_to include('personal best')
          expect(stream_replacements).to contain_exactly("catch_#{best.id}", "catch_#{runner_up.id}")
          expect(chip_frame_ids).to eq(["catch_#{runner_up.id}"])
        end

        it 'PATCH /catches/:id with personal_bests off adds no personal best line' do
          flag_off!
          log(length: 12)
          small = log(length: 10)

          patch catch_path(small), params: { catch: { length: '16' } }, headers: turbo_stream

          expect(response.body).not_to include('personal best')
          expect(chips).to be_empty
        end
      end

      describe 'DELETE /catches/:id' do
        it 'DELETE /catches/:id (turbo_stream) gives the chip to the runner-up' do
          log(length: 9)
          runner_up = log(length: 12)
          best = log(length: 15)

          delete catch_path(best), headers: turbo_stream

          expect(response.body).to include(%(<turbo-stream action="remove" target="catch_#{best.id}">))
          expect(stream_replacements).to eq(["catch_#{runner_up.id}"])
          expect(chip_frame_ids).to eq(["catch_#{runner_up.id}"])
        end

        it 'DELETE the weight-only best moves the chip back to the longest catch, no notice line' do
          weighed = log(weight: 5)
          log(length: 20, weight: 4)
          longest = log(length: 25)

          get catches_path
          expect(chip_frame_ids).to eq(["catch_#{weighed.id}"])

          delete catch_path(weighed), headers: turbo_stream

          expect(response.body).not_to include('personal best')
          expect(stream_replacements).to eq(["catch_#{longest.id}"])
          expect(chip_frame_ids).to eq(["catch_#{longest.id}"])

          get catches_path
          expect(chip_frame_ids).to eq(["catch_#{longest.id}"])
        end

        it 'DELETE /catches/:id with personal_bests off replaces nothing' do
          flag_off!
          log(length: 9)
          log(length: 12)
          best = log(length: 15)

          delete catch_path(best), headers: turbo_stream

          expect(stream_replacements).to be_empty
        end
      end

      describe 'GET /catches' do
        it 'GET /catches marks only the personal best with the PB chip' do
          log(length: 9)
          best = log(length: 15)
          log(length: 12)
          log(length: 20, fish: fish)

          get catches_path

          expect(chip_frame_ids).to eq(["catch_#{best.id}"])
          expect(chips.first['aria-label']).to eq('Personal best Black Crappie')
          expect(chips.first.ancestors('h5').first.text).to include('Black Crappie', 'PB')
        end

        it 'GET /catches with personal_bests off shows no PB chip' do
          flag_off!
          log(length: 9)
          log(length: 15)

          get catches_path

          expect(response.body).to include('Black Crappie')
          expect(chips).to be_empty
        end

        it 'GET /catches with 20 catches across 5 species raises no N+1' do
          species = [crappie, fish] + create_list(:fish, 3)
          20.times { |i| log(fish: species[i % 5], length: 10 + i) }

          queries = sql_queries { get catches_path }

          expect(response).to have_http_status(:ok)
          expect(chips.size).to eq(5)
          # The chips' one ranking query (S2F-151's Your species adds its own, joined to fishes).
          expect(queries.grep(/ROW_NUMBER/).grep_v(/JOIN fishes/).size).to eq(1)
        end
      end

      describe 'GET /catches/:id' do
        it "GET /catches/:id shows the PB chip on the owner's personal best" do
          log(length: 9)
          best = log(length: 15)

          get catch_path(best)

          expect(chip_frame_ids).to eq(["catch_#{best.id}"])
        end

        it 'GET /catches/:id shows no chip on a catch that is not the PB' do
          small = log(length: 9)
          log(length: 15)

          get catch_path(small)

          expect(chips).to be_empty
        end

        # Edited in place by S2F-152 from S2F-150's guard "... shows no chip yet".
        it "GET /catches/:id of another angler's public PB shows the chip" do
          other = create(:user)
          log(length: 9, user: other, public: true)
          theirs = log(length: 15, user: other, public: true)

          queries = sql_queries { get catch_path(theirs) }

          expect(response).to have_http_status(:ok)
          expect(chip_frame_ids).to eq(["catch_#{theirs.id}"])
          expect(chips.first['aria-label']).to eq('Personal best Black Crappie')
          expect(queries.grep(/ROW_NUMBER/).size).to eq(1)
        end

        # S2F-152: another angler's view ranks only the owner's public,
        # not-under-review measured catches; the owner's keeps the full ranking.
        describe "another angler's catch page" do
          let(:owner) { create(:user) }

          def theirs(length, public: true, **attrs) = log(length: length, user: owner, public: public, **attrs)

          it 'a public catch beaten only by a private catch shows the chip to others ' \
             'and nothing of the private catch' do
            theirs(9)
            shown = theirs(15)
            theirs(22, public: false, weight: 6.75, notes: 'Secret slab notes')

            get catch_path(shown)

            expect(chip_frame_ids).to eq(["catch_#{shown.id}"])
            expect(response.body).not_to include('Secret slab notes', '6.75', '22.0 in', '(was')
            expect(page.css('a[href^="/catches/"]').pluck('href').uniq).to eq([catch_path(shown)])
          end

          it 'a public catch beaten by a catch under review shows the chip to others' do
            theirs(9)
            shown = theirs(15)
            create(:report, reportable: theirs(22))

            get catch_path(shown)

            expect(chip_frame_ids).to eq(["catch_#{shown.id}"])
          end

          # By length the 25 in wins, by weight the 20 in / 4 lb: only the
          # private weight-only catch could put others on weight.
          it 'a private weight-only catch does not change the crew chip on a public length-only best' do
            longest = theirs(25)
            weighed = theirs(20, weight: 4)
            theirs(nil, public: false, weight: 2)

            get catch_path(longest)
            expect(chip_frame_ids).to eq(["catch_#{longest.id}"])
            get catch_path(weighed)
            expect(chips).to be_empty
            expect(response.body).not_to include('2.0 lb')

            sign_in owner
            get catches_path
            expect(chip_frame_ids).to eq(["catch_#{weighed.id}"])
          end

          it 'one public measured catch plus a private one shows no chip to others' do
            shown = theirs(15)
            theirs(9, public: false)

            get catch_path(shown)

            expect(response).to have_http_status(:ok)
            expect(chips).to be_empty
          end

          it 'the owner sees the chip on their private PB and not on the public catch it beats' do
            log(length: 9, public: true)
            shown = log(length: 15, public: true)
            private_best = log(length: 22, public: false)

            get catch_path(shown)
            expect(chips).to be_empty

            get catch_path(private_best)
            expect(chip_frame_ids).to eq(["catch_#{private_best.id}"])
          end

          it 'making a bigger catch private does not change what others see' do
            theirs(9)
            shown = theirs(15)
            hidden = theirs(12, public: false)

            sign_in owner
            post catches_path, params: catch_form(length: 30)
            expect(flash[:notice]).to start_with('Catch was successfully logged. New personal best')
            patch catch_path(hidden), params: { catch: { length: '40' } }
            expect(response).to redirect_to(catches_path)
            expect(hidden.reload.length).to eq(40)

            sign_in user
            get catch_path(shown)

            expect(chip_frame_ids).to eq(["catch_#{shown.id}"])
            expect(response.body).not_to include('30.0 in', '40.0 in')
          end

          it "with personal_bests off: no PB chip on another angler's catch page" do
            flag_off!
            theirs(9)
            shown = theirs(15)

            queries = sql_queries { get catch_path(shown) }

            expect(response).to have_http_status(:ok)
            expect(chips).to be_empty
            expect(queries.grep(/ROW_NUMBER|NULLS LAST/)).to be_empty
          end
        end

        it 'GET /catches/:id with personal_bests off shows no PB chip' do
          flag_off!
          log(length: 9)
          best = log(length: 15)

          get catch_path(best)

          expect(chips).to be_empty
        end
      end
    end

    # S2F-162 (flag catch_share_link): the owner's Share button hands out the
    # link behind CatchShare, only where that link would open.
    describe 'the Share button' do
      include ActiveSupport::Testing::TimeHelpers

      let(:walleye) { create(:fish, name: 'Walleye') }
      let(:turbo_stream) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
      let(:checking) { 'The link shows your photo only after it passes an automatic check.' }

      around { |example| travel_to(Time.zone.local(2026, 12, 21, 12, 0, 0)) { example.run } }

      def own_catch(**attrs)
        create(:catch, user: user, fish: walleye, spot: spot, length: 24, public: true, **attrs)
      end

      # Turbo stream bodies come back as a String from parsed_body.
      def page
        Nokogiri::HTML(response.parsed_body.to_s)
      end

      def shares
        page.css('[data-controller="share"]')
      end

      # The ids of the catches whose card carries the button.
      def shared_ids
        shares.map { |share| share.ancestors('turbo-frame').first['id'].delete_prefix('catch_').to_i }
      end

      def card_text(record)
        page.at_css("turbo-frame#catch_#{record.id}").text.squish
      end

      it "shows Share on the owner's public catches" do
        records = [own_catch, own_catch(length: nil, weight: 5.25)]
        get catches_path
        expect(shared_ids).to match_array(records.map(&:id))

        get catch_path(records.first)
        expect(shared_ids).to eq([records.first.id])
        share = shares.sole
        expect(share.ancestors('.m3-spot-card__actions')).to be_present
        expect(share['data-share-title-value']).to eq('24 in walleye on Spot2fish')
        button = share.at_css('button')
        expect(button.to_h).to include('type' => 'button', 'aria-label' => 'Share Walleye',
                                       'class' => 'm3-btn m3-btn--outlined')
        expect(button.text).to include('Share')
        expect(share.at_css('[role="status"]').text).to be_blank
        expect(share.css('input[readonly][hidden]').size).to eq(1)
        # The address is on the button only: a link here would be a Turbo visit into /c/.
        expect(page.css('a').pluck('href').grep(%r{/c/})).to be_empty

        # The whole address opens the page for someone who is not signed in.
        url = share['data-share-url-value']
        expect(url).to start_with('http://www.example.com/c/')
        sign_out user
        get url
        expect(response).to have_http_status(:ok)
        expect(page.css('h1').text).to include('Walleye')
      end

      it "no Share on private, reported or other anglers' catches" do
        shown = own_catch
        private_catch = own_catch(public: false)
        reported = own_catch.tap { |record| create(:report, reportable: record) }
        get catches_path
        expect(shared_ids).to eq([shown.id])

        theirs = create(:catch, :public, fish: walleye)
        [private_catch, reported, theirs].each do |record|
          get catch_path(record)
          expect(response).to have_http_status(:ok)
          expect(shares).to be_empty
          expect(response.body).not_to include('/c/', checking)
        end
      end

      it 'no Share for a suspended angler or with the flag off' do
        record = own_catch
        closing = {
          suspended: -> { create_list(:post, 3, user: user).each { |post| create(:report, reportable: post) } },
          smoke_test: -> { user.update_columns(smoke_test: true) },
          under_age: -> { user.update_columns(birthdate: 17.years.ago.to_date) },
          flag_off: lambda {
            allow(FeatureFlag).to receive(:enabled?).and_call_original
            allow(FeatureFlag).to receive(:enabled?).with(:catch_share_link, anything).and_return(false)
          }
        }
        get catches_path
        expect(shared_ids).to eq([record.id])
        closing.each do |reason, close|
          ActiveRecord::Base.transaction(requires_new: true) do
            close.call
            [catches_path, catch_path(record)].each do |path|
              sign_in User.find(user.id)
              get path
              expect(response).to have_http_status(:ok), "#{reason} #{path}"
              expect(page.at_css("#edit_catch_#{record.id}")).to be_present, "#{reason} #{path}"
              expect(shares).to be_empty, "#{reason} #{path}"
            end
            raise ActiveRecord::Rollback
          end
        end
      end

      it 'update re-renders Share to match' do
        record = own_catch(public: false)

        patch catch_path(record), params: { catch: { public: '1' } }, headers: turbo_stream
        expect(response.media_type).to eq('text/vnd.turbo-stream.html')
        expect(shared_ids).to eq([record.id])

        patch catch_path(record), params: { catch: { public: '0' } }, headers: turbo_stream
        expect(page.at_css("turbo-frame#catch_#{record.id}")).to be_present
        expect(shares).to be_empty
      end

      it 'create renders Share on a new public catch only' do
        details = { fish_id: walleye.id, length: '24', caught_at: '2026-12-20T08:00' }
        post catches_path, params: { catch: details.merge(public: '1') }, headers: turbo_stream
        expect(shared_ids).to eq([user.catches.sole.id])

        post catches_path, params: { catch: details.merge(public: '0', length: '9') }, headers: turbo_stream
        # The older card comes back with its new PB chip, and its button.
        expect(shared_ids).to eq([user.catches.order(:id).first.id])
      end

      it 're-rendered personal-best cards keep Share' do
        smallest = own_catch(length: 9)
        runner_up = own_catch(length: 12)
        private_catch = own_catch(length: 14, public: false)

        details = { fish_id: walleye.id, length: '20', caught_at: '2026-12-20T08:00', public: '1' }
        private_catch.update!(length: 5)
        post catches_path, params: { catch: details }, headers: turbo_stream
        best = user.catches.order(:id).last
        expect(shared_ids).to contain_exactly(best.id, runner_up.id)

        patch catch_path(best), params: { catch: { length: '10' } }, headers: turbo_stream
        expect(shared_ids).to contain_exactly(best.id, runner_up.id)

        delete catch_path(runner_up), headers: turbo_stream
        expect(shared_ids).to eq([best.id])

        # A private card that is rendered again still has none.
        best.update!(length: 4)
        smallest.update!(length: 3)
        private_catch.update!(length: 2)
        extra = own_catch(length: 30)
        best.update!(public: false)
        delete catch_path(extra), headers: turbo_stream
        expect(page.at_css("turbo-frame#catch_#{best.id}")).to be_present
        expect(shares).to be_empty
      end

      it 'says the photo is still being checked' do
        record = own_catch
        blob = attach_screened_photo(record, verdict: nil)
        [catches_path, catch_path(record)].each do |path|
          get path
          expect(card_text(record)).to include(checking), path
        end
        patch catch_path(record), params: { catch: { notes: 'At dawn' } }, headers: turbo_stream
        expect(card_text(record)).to include(checking)

        PhotoScreening.record_verdict(blob.id, safe: true)
        get catches_path
        expect(shared_ids).to eq([record.id])
        expect(response.body).not_to include(checking)
      end

      it 'no photo line without a photo' do
        shown = own_catch
        private_catch = own_catch(public: false)
        attach_screened_photo(private_catch, verdict: nil)

        get catches_path

        expect(shared_ids).to eq([shown.id])
        expect(response.body).not_to include(checking)
      end
    end

    # S2F-151 (flag personal_bests): the owner's "Your species" list on the logbook.
    describe 'Your species' do
      include ActiveSupport::Testing::TimeHelpers

      let(:crappie) { create(:fish, name: 'black crappie') }

      around { |example| travel_to(Time.zone.local(2026, 12, 21, 12, 0, 0)) { example.run } }

      def log(length: nil, weight: nil, at: 1.day.ago, **attrs)
        create(:catch, user: user, fish: crappie, spot: nil, length: length, weight: weight, caught_at: at, **attrs)
      end

      def page = response.parsed_body

      def section = page.at_css('details#your_species')

      def rows = section.css('li.m3-species-summary__row')

      def row_for(name) = rows.find { |row| row.text.include?(name) }

      # What the summary says, without its aria-hidden icon ligature.
      def summary_text
        summary = section.at_css('summary').dup
        summary.css('[aria-hidden="true"]').each(&:remove)
        summary.text.squish
      end

      def flag_off!
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:personal_bests, anything).and_return(false)
      end

      it 'GET /catches shows Your species with the count of distinct species across all pages' do
        species = create_list(:fish, 3)
        21.times { |i| log(fish: species[i % 3], length: 5 + i, at: (i + 1).days.ago) }
        log(fish: crappie, public: false, at: 30.days.ago)

        get catches_path

        expect(response).to have_http_status(:ok)
        expect(page.css('turbo-frame#catches turbo-frame[id^="catch_"]').size).to eq(20)
        expect(section).to be_present
        expect(section['open']).to be_nil
        expect(summary_text).to eq('Your species · 4')
        expect(rows.size).to eq(4)
        expect(section.ancestors('turbo-frame')).to be_empty
        # Not the catch form's expander classes: the form opens on this page
        # (new_catch frame) and its ".m3-catch-details__summary" must stay unique.
        expect(page.css('.m3-catch-details, .m3-catch-details__summary')).to be_empty
        # Above the catch list.
        expect(response.body.index('id="your_species"')).to be < response.body.index('id="catches"')
      end

      it 'GET /catches with no catches has no Your species section' do
        create(:catch, user: create(:user), fish: crappie)

        queries = sql_queries { get catches_path }

        expect(response).to have_http_status(:ok)
        expect(section).to be_nil
        expect(response.body).not_to include('Your species')
        expect(response.body).to include('No catches logged yet')
        expect(queries.grep(/ROW_NUMBER/)).to be_empty
      end

      it 'Your species rows show count, best length/weight and date; unmeasured species say No size logged yet' do
        bass = fish
        walleye = create(:fish, name: 'Walleye')
        log(length: 12, weight: 1.5, at: 5.days.ago)
        log(length: 15, at: Time.zone.local(2026, 3, 4, 9, 0, 0))
        log(length: nil, weight: nil)
        log(weight: 2.4, fish: bass, at: Time.zone.local(2026, 11, 2, 9, 0, 0))
        log(fish: walleye)
        log(fish: walleye)

        get catches_path

        expect(rows.map { |row| row.at_css('.m3-species-summary__name').text.squish })
          .to eq(['Black Crappie', 'Largemouth Bass', 'Walleye'])
        expect(row_for('Black Crappie').text.squish).to include('3 catches', 'Best: 15 in · — · Mar 4, 2026')
        expect(row_for('Largemouth Bass').text.squish).to include('1 catch', 'Best: — · 2.4 lb · Nov 2, 2026')
        expect(row_for('Largemouth Bass').text).not_to include('1 catches')
        expect(row_for('Walleye').text.squish).to include('2 catches', 'No size logged yet')
        expect(row_for('Walleye').text).not_to include('Best:')
        expect(row_for('Black Crappie').text).not_to include('No size logged yet')
      end

      it 'GET /catches: Your species shows the weighed best when the species has a weight-only catch' do
        log(weight: 5, at: Time.zone.local(2026, 12, 2, 9, 0, 0))
        log(length: 20, weight: 4)
        log(length: 25)

        get catches_path

        expect(row_for('Black Crappie').text.squish).to include('3 catches', 'Best: — · 5 lb · Dec 2, 2026')
      end

      it 'Your species rows print length and weight together on a fully measured best' do
        log(length: 18.5, weight: 3.25, at: Time.zone.local(2026, 2, 28, 9, 0, 0))

        get catches_path

        expect(rows.sole.text.squish).to include('1 catch', 'Best: 18.5 in · 3.25 lb · Feb 28, 2026')
      end

      it 'Your species row links to the best catch' do
        log(length: 12)
        best = log(length: 15)
        walleye = create(:fish, name: 'Walleye')
        log(fish: walleye)

        get catches_path

        expect(row_for('Black Crappie').css('a').pluck('href')).to eq([catch_path(best)])
        expect(row_for('Walleye').css('a')).to be_empty
      end

      it "Your species only lists current_user's catches" do
        other = create(:user)
        log(length: 10)
        create(:catch, user: other, fish: fish, length: 40, public: true)
        create(:catch, user: other, fish: crappie, length: 50, public: true)

        get catches_path

        expect(summary_text).to eq('Your species · 1')
        expect(rows.sole.text).to include('Best: 10 in')
        expect(response.body).not_to include('Largemouth Bass')
      end

      it 'Your species never names a spot' do
        own_spot = create(:spot, users: [user], name: 'Honey Hole Cove')
        log(length: 10, spot: own_spot)

        get catches_path

        expect(section.text).not_to include('Honey Hole Cove')
      end

      it 'GET /catches/:id has no Your species section' do
        best = log(length: 15)

        get catch_path(best)

        expect(response).to have_http_status(:ok)
        expect(section).to be_nil
        expect(response.body).not_to include('Your species')
      end

      it 'the feed and discover have no Your species section' do
        log(length: 15, public: true)
        log(length: 12, public: true)

        %w[/feed /discover].each do |path|
          get path

          expect(response).to have_http_status(:ok)
          expect(section).to be_nil
          expect(response.body).not_to include('Your species')
        end
      end

      it 'GET /catches?page=2 as a frame request of the catches frame skips the section and its query' do
        21.times { |i| log(length: i + 1, at: (i + 1).hours.ago) }

        queries = sql_queries { get catches_path(page: 2), headers: { 'Turbo-Frame' => 'catches' } }

        expect(response).to have_http_status(:ok)
        expect(section).to be_nil
        # The PB chips' ranking still runs; the summary's (it joins the species names) does not.
        expect(queries.grep(/ROW_NUMBER/).grep(/fishes/)).to be_empty

        get catches_path(page: 2)

        expect(summary_text).to eq('Your species · 1')
      end

      it 'GET /catches with many species raises no N+1' do
        species = create_list(:fish, 8)
        species.each_with_index do |kind, i|
          log(fish: kind, length: 10 + i)
          log(fish: kind, weight: i + 1)
          log(fish: kind)
        end

        queries = sql_queries { get catches_path }

        expect(response).to have_http_status(:ok)
        expect(rows.size).to eq(8)
        # One for the PB chips, one for the summary (species names joined in).
        expect(queries.grep(/ROW_NUMBER/).size).to eq(2)
      end

      it 'with personal_bests off: no Your species section' do
        flag_off!
        log(length: 15)

        queries = sql_queries { get catches_path }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Black Crappie')
        expect(section).to be_nil
        expect(response.body).not_to include('Your species')
        expect(queries.grep(/ROW_NUMBER/)).to be_empty
      end
    end

    describe 'GET /catches/:id (visibility)' do
      it 'GET /catches/:id of a deleted catch redirects with Record not found' do
        mine = create(:catch, user: user, fish: fish, spot: spot)
        theirs = create(:catch, :public, user: create(:user), fish: fish)
        paths = [catch_path(mine), catch_path(theirs)]
        mine.destroy!
        theirs.destroy!

        paths.each do |path|
          get path
          expect(response).to redirect_to(spots_path)
          expect(flash[:alert]).to eq('Record not found')
        end
      end

      it 'hides another angler\'s private catch' do
        catch = create(:catch, user: create(:user))
        get catch_path(catch)
        expect(response).to redirect_to(spots_path)
        expect(flash[:alert]).to eq('Record not found')
      end

      it 'shows another angler\'s public catch' do
        catch = create(:catch, :public, user: create(:user), fish: fish)
        get catch_path(catch)
        expect(response).to have_http_status(:ok)
      end

      it 'hides an under-review public catch from a non-owner' do
        catch = create(:catch, :public, user: create(:user), fish: fish)
        create(:report, reportable: catch)

        get catch_path(catch)

        expect(response).to redirect_to(catches_path)
        follow_redirect!
        expect(response.body).to include('under review')
      end
    end

    describe 'moderation' do
      it 'blocks a suspended user from logging a catch' do
        3.times { create(:report, reportable: create(:post, user: user)) }

        expect do
          post catches_path, params: { catch: { fish_id: fish.id, spot_id: spot.id,
                                                caught_at: 1.day.ago.strftime('%Y-%m-%dT%H:%M') } }
        end.not_to change(Catch, :count)
        expect(response).to redirect_to(feed_path)
      end
    end

    # S2F-176: the "Your shared catches" list was removed, with no redirect.
    it 'the old shared catches addresses are gone' do
      record = create(:catch, :public, user: user)

      get '/shared_catches'
      expect(response).to have_http_status(:not_found)
      patch "/shared_catches/#{record.id}"
      expect(response).to have_http_status(:not_found)
      delete '/shared_catches/note'
      expect(response).to have_http_status(:not_found)

      expect(record.reload).to be_public
    end

    # QA (S2F-061): what the developer's examples do not reach.
    describe 'GET /catches/new?spot_id= edge cases' do
      def chosen_spot_ids
        select = response.parsed_body.at_css('md-outlined-select[name="catch[spot_id]"]')
        select.css('md-select-option').select { |option| option['selected'] }.pluck('value')
      end

      def plain_form
        get new_catch_path
        [response.status, response.parsed_body.at_css('md-outlined-select[name="catch[spot_id]"]').to_html]
      end

      def form_for(spot_id)
        get "#{new_catch_path}?#{spot_id}"
        [response.status, response.parsed_body.at_css('md-outlined-select[name="catch[spot_id]"]').to_html]
      end

      it 'shows the plain form for a stranger id with trailing text, an out-of-range id and array/hash params' do
        spot
        stranger_spot = create(:spot, users: [create(:user)])
        plain = plain_form

        ["spot_id=#{stranger_spot.id}abc", "spot_id=#{stranger_spot.id}.0x", 'spot_id=99999999999999999999999',
         "spot_id[]=#{stranger_spot.id}", "spot_id[x]=#{stranger_spot.id}", 'spot_id=%20'].each do |query|
          expect(form_for(query)).to eq(plain), "#{query} changed the form"
        end
        expect(plain.first).to eq(200)
      end

      it 'shows the plain form for a spot of an angler who blocked the viewer' do
        blocker = create(:user)
        blocked_spot = create(:spot, :public, users: [blocker])
        Block.create!(blocker: blocker, blocked: user)
        plain = plain_form

        expect(form_for("spot_id=#{blocked_spot.id}")).to eq(plain)
      end

      it 'preselects a spot the viewer co-owns with another angler' do
        co_owned = create(:spot, users: [create(:user), user], name: 'Shared Bank')

        get new_catch_path(spot_id: co_owned.id)

        expect(chosen_spot_ids).to eq([co_owned.id.to_s])
      end

      it 'preselects in the Hotwire Native app variant too' do
        spot

        get new_catch_path(spot_id: spot.id),
            headers: { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS' }

        expect(response).to have_http_status(:ok)
        expect(chosen_spot_ids).to eq([spot.id.to_s])
      end

      it 'follows the flag stage: admins-only preselects for an admin and not for a member' do
        spot
        admin = create(:user, :admin)
        admin_spot = create(:spot, users: [admin])
        stub_const('ENV', ENV.to_h.merge('FEATURE_SPOT_PATTERNS' => 'admins'))

        get new_catch_path(spot_id: spot.id)
        expect(chosen_spot_ids).to eq([''])

        sign_in admin
        get new_catch_path(spot_id: admin_spot.id)
        expect(chosen_spot_ids).to eq([admin_spot.id.to_s])
      end

      it 'saving the preselected form unchanged logs the catch at that spot' do
        spot
        get new_catch_path(spot_id: spot.id)
        preselected = chosen_spot_ids.first

        expect do
          post catches_path, params: { catch: { fish_id: fish.id, spot_id: preselected,
                                                caught_at: 1.hour.ago.strftime('%Y-%m-%dT%H:%M') } }
        end.to change(Catch, :count).by(1)
        expect(Catch.last.spot).to eq(spot)
      end
    end
  end

  it 'new with spot_id still redirects a guest to sign in' do
    get new_catch_path(spot_id: create(:spot).id)

    expect(response).to redirect_to(new_user_session_path)
  end
end

# S2F-100 QA: unhappy paths for the smart catch form the developer's examples
# above do not reach (stranger's spot link, a spot only shared with you, a
# failed save that sent nothing, update, the iOS shell, signed out).
RSpec.describe 'Catches smart catch form (QA)', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:fish) { create(:fish, name: 'Largemouth Bass') }
  let(:spot) { create(:spot, users: [user], name: 'Secret Lake') }
  let(:now) { Time.zone.local(2026, 6, 1, 18, 0, 0) }

  around { |example| travel_to(now) { example.run } }

  def form
    response.parsed_body
  end

  def chosen_spot_ids
    form.at_css('md-outlined-select[name="catch[spot_id]"]').css('md-select-option')
        .select { |option| option['selected'] }.pluck('value')
  end

  def bait_value
    form.at_css('md-outlined-text-field#catch_bait_used')['value']
  end

  def baits_json
    JSON.parse(form.at_css('form[data-controller~="catch-prefill"]')['data-catch-prefill-baits-value'])
  end

  def own_catch(at:, ago: 1.hour, bait: nil, fish_record: fish)
    create(:catch, user: user, fish: fish_record, spot: at, caught_at: now - ago, bait_used: bait)
  end

  it 'new for a signed-out visitor redirects to sign in' do
    get new_catch_path

    expect(response).to redirect_to(new_user_session_path)
  end

  context 'when signed in' do
    before { sign_in user }

    it 'a stranger\'s spot_id in the link never preselects their spot or shows their bait' do
      stranger = create(:user)
      their_spot = create(:spot, :public, users: [stranger], name: 'Stranger Cove')
      create(:catch, user: stranger, fish: fish, spot: their_spot, caught_at: now - 1.minute, bait_used: 'Stranger jig')
      own_catch(at: spot, bait: 'Wacky Senko')

      get new_catch_path(spot_id: their_spot.id)

      expect(response).to have_http_status(:ok)
      expect(chosen_spot_ids).to eq([spot.id.to_s])
      expect(bait_value).to eq('Wacky Senko')
      expect(response.body).not_to include('Stranger Cove', 'Stranger jig')
      expect(baits_json).to eq(spot.id.to_s => 'Wacky Senko')
    end

    it 'a spot only shared with you is never preselected and its bait never rides on the form' do
      owner = create(:user)
      shared = create(:spot, users: [owner], name: 'Shared Only Creek')
      create(:spot_share, spot: shared, user: user)
      own_catch(at: shared, ago: 30.minutes, bait: 'Shared spinner')
      create(:catch, user: owner, fish: fish, spot: shared, caught_at: now - 1.minute, bait_used: 'Owner crank')

      get new_catch_path

      expect(chosen_spot_ids).to eq([''])
      expect(bait_value).to be_nil
      expect(baits_json).to eq({})
      expect(response.body).not_to include('Shared spinner', 'Owner crank')
    end

    it 'saves a species picked from Your usual' do
      usual = create(:fish, name: 'Usual Walleye')
      2.times { own_catch(at: spot, ago: 3.days, fish_record: usual) }

      get new_catch_path
      expect(form.css('#catch_fish_id_list > li').map(&:text).first(2)).to eq(['Your usual', 'Usual Walleye'])

      expect do
        post catches_path, params: { catch: { fish_id: usual.id, spot_id: spot.id, bait_used: '',
                                              caught_at: now.strftime('%Y-%m-%dT%H:%M') } }
      end.to change(user.catches, :count).by(1)
      expect(user.catches.order(:id).last.fish).to eq(usual)
    end

    it 'a failed create that sent no spot and no bait is not filled in again' do
      own_catch(at: spot, bait: 'Wacky Senko')

      post catches_path, params: { catch: { fish_id: fish.id, spot_id: '', bait_used: '', caught_at: '' } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(chosen_spot_ids).to eq([''])
      expect(bait_value).to be_blank
      expect(response.body).not_to include('Wacky Senko', 'data-catch-prefill')
    end

    it 'a failed update shows no Your usual group and no prefill' do
      own_catch(at: spot, bait: 'Wacky Senko')
      old = own_catch(at: spot, ago: 3.days, bait: 'Its own bait')

      patch catch_path(old), params: { catch: { caught_at: '' } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(form.css('.m3-combobox__group')).to be_empty
      expect(form.at_css('#catch_prefill_note')).to be_nil
      expect(response.body).not_to include('data-catch-prefill')
    end

    it 'the iOS shell (:app variant) gets the same prefill' do
      own_catch(at: spot, bait: 'Wacky Senko')

      get new_catch_path, headers: { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }

      expect(response).to have_http_status(:ok)
      expect(chosen_spot_ids).to eq([spot.id.to_s])
      expect(bait_value).to eq('Wacky Senko')
      expect(form.at_css('#catch_prefill_note').text.squish)
        .to eq('Spot from your last catch: Secret Lake. Bait from your last catch there: Wacky Senko.')
    end
  end

  # S2F-101 QA: the prefill marker on paths the developer's examples did not take.
  # The clock is frozen by the enclosing describe's around hook.
  describe 'smart catch form prefill marker (QA)' do
    let(:kept_prefill) { { spot_id: spot.id.to_s, bait: 'Wacky Senko' } }

    def catch_params(**attrs)
      { fish_id: fish.id, caught_at: now.strftime('%Y-%m-%dT%H:%M') }.merge(attrs)
    end

    def hidden_prefill
      response.parsed_body.css('input[type="hidden"][name^="prefill["]').to_h do |input|
        [input['name'][/\[(.+)\]/, 1], input['value']]
      end
    end

    it 'a signed-out create with prefill fields saves nothing and asks for sign in' do
      expect do
        post catches_path, params: { prefill: kept_prefill, catch: catch_params(spot_id: spot.id) }
      end.not_to change(Catch, :count)
      expect(response).to redirect_to(new_user_session_path)
    end

    context 'when signed in' do
      before { sign_in user }

      it 'a failed save fixed with another bait is marked changed, not kept' do
        post catches_path, params: { prefill: kept_prefill,
                                     catch: catch_params(spot_id: spot.id, bait_used: 'Wacky Senko', caught_at: '') }
        expect(response).to have_http_status(:unprocessable_content)

        post catches_path, params: { prefill: hidden_prefill,
                                     catch: catch_params(spot_id: spot.id, bait_used: 'Topwater Frog') }

        expect(response).to redirect_to(catches_path)
        expect(Catch.where(user: user).pluck(:logged_via)).to eq(%w[smart_form_changed])
      end

      it "a prefill naming someone else's spot cannot mark a catch kept or attach that spot" do
        stranger_spot = create(:spot, users: [create(:user)], name: 'Not Yours')

        post catches_path, params: { prefill: { spot_id: stranger_spot.id.to_s, bait: 'Wacky Senko' },
                                     catch: catch_params(spot_id: stranger_spot.id, bait_used: 'Wacky Senko') }

        record = Catch.find_by(user: user)
        expect(record).to have_attributes(spot_id: nil, logged_via: 'smart_form_changed')
        expect(response.body).not_to include('Not Yours')
      end

      it 'a bait differing only in case counts as changed' do
        post catches_path, params: { prefill: kept_prefill,
                                     catch: catch_params(spot_id: spot.id, bait_used: 'wacky senko') }

        expect(Catch.where(user: user).pluck(:logged_via)).to eq(%w[smart_form_changed])
      end

      it 'a bite mode catch stays bite_mode even with prefill fields in the request' do
        post bite_catches_path, params: { spot_id: spot.id, since: now.to_i, fish_id: fish.id, prefill: kept_prefill },
                                headers: { 'Accept' => 'text/vnd.turbo-stream.html, text/html' }

        expect(Catch.where(user: user).pluck(:logged_via)).to eq(%w[bite_mode])
      end
    end
  end
end

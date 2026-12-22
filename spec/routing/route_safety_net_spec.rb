# frozen_string_literal: true

require 'rails_helper'

# One example per route, generated from Rails.application.routes, so a route
# added to config/routes.rb is checked without anyone remembering to write a
# spec for it. The rule is "closed unless listed": see spec/support/route_access.rb.
#
# "Refused" is checked two ways: the response (sign-in redirect or 401), and
# the fact that the action method never ran (RouteCoverage.reached_during_example),
# which holds whatever the response looks like.
#
# `route_sweep: true` keeps these requests out of the per-action coverage
# record in spec/support/route_coverage.rb: touching a route here must not
# count as testing it.
RSpec.describe 'Route safety net', :route_sweep, type: :request do
  def call(entry, **)
    public_send(entry.verb.downcase, entry.path, **)
  end

  def reached
    RouteCoverage.reached_during_example.to_a
  end

  describe 'the access lists (spec/support/route_access.rb)' do
    let(:routed) { RouteCoverage.all_routed_actions }

    it 'lists only public actions that are still routed' do
      expect(RouteAccess::PUBLIC.keys - routed).to be_empty
    end

    it 'classifies every framework route, and nothing that is gone' do
      framework = routed.select { |key| RouteCoverage.framework?(key) }

      expect(RouteAccess::FRAMEWORK.keys).to match_array(framework)
    end

    it 'never lists an admin action as public' do
      expect(RouteAccess::PUBLIC.keys.select { |key| RouteAccess.admin_only?(key) }).to be_empty
    end

    it 'lists only admin-only actions that are still routed' do
      expect(RouteAccess::ADMIN_ONLY_OUTSIDE_NAMESPACE.keys - routed).to be_empty
    end
  end

  describe 'the route coverage lists (spec/support/route_coverage.rb)' do
    it 'name only actions that are still routed' do
      listed = RouteCoverage::SYSTEM_SPEC_ONLY.keys + RouteCoverage::UNTESTED.keys

      expect(listed - RouteCoverage.app_routed_actions).to be_empty
    end

    it 'give a reason for every entry' do
      expect(RouteCoverage::UNTESTED.values).to all(be_present)
      expect(RouteCoverage::SYSTEM_SPEC_ONLY.values).to all(start_with('spec/system/'))
    end
  end

  # The check itself runs after the suite (it needs to know what every other
  # spec reached). These examples pin its logic.
  describe 'RouteCoverage.failure_message' do
    let(:everything) { RouteCoverage.app_routed_actions - RouteCoverage::SYSTEM_SPEC_ONLY.keys }

    def message(reached_keys, request_specs_complete: true, system_specs_complete: false)
      RouteCoverage.failure_message(reached_keys:, request_specs_complete:, system_specs_complete:)
    end

    it 'is silent when every routed action was reached' do
      expect(message(everything - RouteCoverage::UNTESTED.keys)).to be_nil
    end

    it 'names a routed action no request spec reached' do
      expect(message(everything - RouteCoverage::UNTESTED.keys - ['spots#destroy']))
        .to include('no request or controller spec reaches', '  spots#destroy')
    end

    it 'never fails a partial run' do
      expect(message([], request_specs_complete: false)).to be_nil
    end

    it 'does not count framework routes' do
      expect(RouteCoverage.app_routed_actions.grep(%r{\A(rails|active_storage|action_mailbox|turbo/native)/}))
        .to be_empty
    end

    it 'covers the routes this app defines' do
      expect(RouteCoverage.app_routed_actions).to include('spots#show', 'admin/reports#remove',
                                                          'api/v1/device_tokens#destroy', 'users/sessions#create')
    end
  end

  describe 'every route points at an action that exists' do
    RouteCoverage.entries.reject { |entry| RouteCoverage.framework?(entry.key) }.each do |entry|
      it entry.label do
        controller = "#{entry.key.split('#').first.camelize}Controller".constantize

        expect(controller.new).to be_available_action(entry.key.split('#').last)
      end
    end
  end

  describe 'a signed-out request' do
    RouteAccess.protected_entries.each do |entry|
      it "is refused by #{entry.label}" do
        expect { call(entry) }.not_to(change { [ActionMailer::Base.deliveries.size, enqueued_jobs.size] })

        # `GET /` is the one path that is both: the feed for members, the
        # public landing page for everyone else.
        expect(reached - RouteAccess::PUBLIC.keys).to be_empty
        expect(response).to redirect_to(new_user_session_path) if reached.empty?
      end

      it "is refused by #{entry.label} when it asks for JSON or a Turbo Stream" do
        call(entry, headers: { 'Accept' => 'application/json' })
        expect(reached - RouteAccess::PUBLIC.keys).to be_empty
        expect(response).to have_http_status(:unauthorized) if reached.empty?

        # Turbo follows the redirect to the sign-in page.
        call(entry, headers: { 'Accept' => 'text/vnd.turbo-stream.html' })
        expect(reached - RouteAccess::PUBLIC.keys).to be_empty
        expect(response).to redirect_to(new_user_session_path) if reached.empty?
      end
    end
  end

  describe 'a member who has not agreed to the terms' do
    # The factory validates acceptance, so the flag is cleared after create.
    let(:member) { create(:user).tap { |user| user.update_column(:agreed_to_terms, false) } }

    before { sign_in member }

    RouteAccess.protected_entries.each do |entry|
      it "is signed out by #{entry.label}" do
        call(entry)

        expect(reached - RouteAccess::PUBLIC.keys).to be_empty
        expect(flash[:alert]).to eq('Please agree to terms and conditions.') if reached.empty?

        get spots_path
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe 'a member who is not an admin' do
    let(:member) { create(:user) }

    before { sign_in member }

    it 'has admin-only routes to be refused from' do
      expect(RouteAccess.admin_entries.size).to be >= 15
    end

    RouteAccess.admin_entries.select { |entry| entry.key.start_with?('admin/') }.each do |entry|
      it "is refused by #{entry.label}" do
        expect { call(entry) }.not_to(change { [ActionMailer::Base.deliveries.size, enqueued_jobs.size] })

        expect(reached).to be_empty
        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq('Admin: Access Denied')
      end
    end

    it 'is sent from the old GET /sentry_test to /admin/sentry_test and refused there, not given the deliberate error' do
      expect { get '/sentry_test' }.not_to raise_error
      expect(response).to redirect_to('/admin/sentry_test')

      expect { follow_redirect! }.not_to raise_error
      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq('Admin: Access Denied')
    end
  end

  describe 'framework routes nothing in this app uses' do
    RouteAccess.framework_entries(:closed).each do |entry|
      it "#{entry.label} refuses a guest and a signed-in member" do
        call(entry)
        expect(reached).to be_empty
        expect(response.status).to be_in([401, 403, 404])

        sign_in create(:user)
        call(entry)
        expect(reached).to be_empty
        expect(response.status).to be_in([401, 403, 404])
      end
    end
  end

  describe 'framework routes guarded by a signed value in the URL' do
    RouteAccess.framework_entries(:token).each do |entry|
      it "#{entry.label} answers 404 to a made-up value" do
        params = entry.segments.index_with { 'made-up' }

        expect { public_send(entry.verb.downcase, entry.path(params)) }.not_to change(ActiveStorage::Blob, :count)
        expect(response).to have_http_status(:not_found)
      end
    end
  end
end

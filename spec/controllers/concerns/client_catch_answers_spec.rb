# frozen_string_literal: true

require 'rails_helper'

# The answers BiteModeController and CatchesController share (S2F-200), on a
# controller of their own. Both real routes are in
# spec/requests/catch_client_uuid_spec.rb.
RSpec.describe ClientCatchAnswers, type: :controller do
  controller(ApplicationController) do
    include ClientCatchAnswers

    before_action :check_catch_sender, :confirm_saved_catch, :block_suspended_poster, only: :create

    # Refuses with the code it is sent.
    def index
      raise ClientCatch::Refused.new(params[:code].to_sym, params[:messages])
    end

    # Logs the fish params[:times] times. The second save meets the unique
    # index, as the slower of two simultaneous requests does.
    def create
      params[:times].to_i.times { Catch.create!(user: current_user, fish: Fish.first, client_uuid:, caught_at: now) }
      answer_catch(:saved, late: sent_late?)
    end

    # A duplicate on some other index.
    def update
      raise ActiveRecord::RecordNotUnique, 'another index'
    end

    private

    def now = Time.current

    def answer_already_saved(saved) = answer_catch(:already_saved, id: saved.id)
  end

  let(:user) { create(:user) }
  let(:uuid) { '0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11' }

  before do
    create(:fish)
    sign_in user
  end

  def body = response.parsed_body

  def save(**overrides)
    post :create, params: { client_uuid: uuid, angler_id: user.id, times: 1 }.merge(overrides), format: :json
  end

  describe 'a refusal' do
    { stale_token: 422, other_angler: 409, suspended: 403, spot_gone: 404, species_gone: 404, too_old: 422,
      invalid: 422 }.each do |code, status|
      it "#{code} is a #{status} that names the uuid" do
        get :index, params: { code: code, client_uuid: uuid }, format: :json

        expect(response.status).to eq(status)
        expect(body).to eq('client_uuid' => uuid, 'error' => code.to_s)
      end
    end

    it 'carries messages when there are some' do
      get :index, params: { code: 'invalid', messages: ["Weight can't be less than 0"] }, format: :json

      expect(body).to eq('client_uuid' => nil, 'error' => 'invalid', 'messages' => ["Weight can't be less than 0"])
    end
  end

  describe 'the sender' do
    it 'saves for the signed-in angler and names the uuid in lower case' do
      expect { save(client_uuid: uuid.upcase) }.to change { user.catches.where(client_uuid: uuid).count }.from(0).to(1)

      expect(response).to have_http_status(:ok)
      expect(body).to eq('client_uuid' => uuid, 'result' => 'saved', 'late' => false)
    end

    it 'another angler, or none, is other_angler and nothing is saved' do
      [create(:user).id, '', "#{user.id} "].each do |angler_id|
        expect { save(angler_id: angler_id) }.not_to change(Catch, :count)
        expect(response).to have_http_status(:conflict)
        expect(body['error']).to eq('other_angler')
      end
    end

    it 'a missing or malformed uuid is invalid and nothing is saved' do
      ['', 'not-a-uuid', "#{uuid}0"].each do |sent|
        expect { save(client_uuid: sent) }.not_to change(Catch, :count)
        expect(response).to have_http_status(:unprocessable_content)
        expect(body).to eq('client_uuid' => nil, 'error' => 'invalid',
                           'messages' => ['Client uuid is missing or not a UUID'])
      end
    end

    it 'only late=1 is late' do
      late = { '1' => true, '0' => false, 'true' => false }
      answers = late.keys.map do |sent|
        save(late: sent, times: 0)
        body['late']
      end

      expect(answers).to eq(late.values)
    end
  end

  describe 'a suspended poster' do
    before { 3.times { create(:report, reportable: create(:post, user: user)) } }

    it 'is refused a new catch' do
      expect { save }.not_to change(Catch, :count)

      expect(response).to have_http_status(:forbidden)
      expect(body).to eq('client_uuid' => uuid, 'error' => 'suspended')
    end

    it 'is still told that an earlier one was saved' do
      saved = create(:catch, user: user, client_uuid: uuid)

      expect { save }.not_to change(Catch, :count)

      expect(response).to have_http_status(:ok)
      expect(body).to eq('client_uuid' => uuid, 'result' => 'already_saved', 'id' => saved.id)
    end
  end

  describe 'a duplicate the database refused' do
    it 'is already_saved when the catch with that uuid is there' do
      expect { save(times: 2) }.to change(user.catches, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(body).to eq('client_uuid' => uuid, 'result' => 'already_saved', 'id' => user.catches.sole.id)
    end

    it "is raised again when no catch of the angler's has that uuid" do
      create(:catch, user: create(:user), client_uuid: uuid)

      expect { patch :update, params: { id: 1, client_uuid: uuid }, format: :json }
        .to raise_error(ActiveRecord::RecordNotUnique, 'another index')
    end

    it 'is raised again when the request has no uuid' do
      create(:catch, user: user)

      expect { patch :update, params: { id: 1 }, format: :json }
        .to raise_error(ActiveRecord::RecordNotUnique, 'another index')
    end
  end
end

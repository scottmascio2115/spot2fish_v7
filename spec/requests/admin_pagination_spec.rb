# frozen_string_literal: true

require 'rails_helper'

# The Skipper message audit trail and the email-prospect list used to render
# every row. Both are now paged 50 at a time, newest first.
RSpec.describe 'Admin list pagination', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:now) { Time.zone.local(2026, 6, 1, 12) }

  describe 'GET /admin/messages' do
    before do
      chat = create(:chat)
      rows = Array.new(55) do |i|
        { chat_id: chat.id, role: 'user', content: "audit-row-#{format('%03d', i + 1)}",
          created_at: now + i.minutes, updated_at: now }
      end
      Message.insert_all!(rows)
    end

    it 'shows an admin the newest 50 on page 1 and the rest on page 2' do
      sign_in admin

      get admin_messages_path

      expect(response).to have_http_status(:ok)
      expect(response.body.scan(/audit-row-\d{3}/)).to eq((6..55).map { |i| format('audit-row-%03d', i) }.reverse)
      expect(response.body).to include('<nav class="pagination"', admin_messages_path(page: 2))

      get admin_messages_path(page: 2)

      expect(response.body.scan(/audit-row-\d{3}/)).to eq((1..5).map { |i| format('audit-row-%03d', i) }.reverse)
    end

    it 'loads only one page of messages' do
      sign_in admin

      loads = sql_queries { get admin_messages_path }.grep(/\ASELECT "messages"\.\* FROM "messages"/)

      expect(loads.size).to eq(1)
      expect(loads.first).to include('LIMIT')
    end

    it 'renders an empty page past the end rather than failing' do
      sign_in admin

      get admin_messages_path(page: 9)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to match(/audit-row-\d{3}/)
    end

    it 'still refuses a non-admin, on any page' do
      sign_in create(:user)

      get admin_messages_path(page: 2)

      expect(response).to redirect_to(root_path)
    end

    it 'still sends a guest to sign in' do
      get admin_messages_path

      expect(response).to redirect_to(new_user_session_path)
    end
  end

  describe 'GET /admin/email_prospects' do
    before do
      rows = Array.new(55) do |i|
        { email: "lead-#{format('%03d', i + 1)}@example.com", created_at: now + i.minutes, updated_at: now }
      end
      EmailProspect.insert_all!(rows)
    end

    def listed_leads
      response.body.scan(/lead-\d{3}@example\.com/)
    end

    def row_numbers
      response.body.scan(%r{<tr>\s*<td>(\d+)</td>}).flatten.map(&:to_i)
    end

    it 'shows an admin the newest 50 on page 1 and the rest on page 2' do
      sign_in admin

      get admin_email_prospects_path

      expect(response).to have_http_status(:ok)
      expect(listed_leads).to eq((6..55).map { |i| format('lead-%03d@example.com', i) }.reverse)
      expect(row_numbers).to eq((1..50).to_a)
      expect(response.body).to include('<nav class="pagination"', admin_email_prospects_path(page: 2))

      get admin_email_prospects_path(page: 2)

      expect(listed_leads).to eq((1..5).map { |i| format('lead-%03d@example.com', i) }.reverse)
      expect(row_numbers).to eq((51..55).to_a)
    end

    it 'keeps the add-prospect form on every page' do
      sign_in admin

      get admin_email_prospects_path(page: 2)

      expect(response.body).to include('Add Prospect')
    end

    it 'still refuses a non-admin, on any page' do
      sign_in create(:user)

      get admin_email_prospects_path(page: 2)

      expect(response).to redirect_to(root_path)
      expect(response.body).not_to include('lead-')
    end
  end
end

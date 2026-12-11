# frozen_string_literal: true

require 'rails_helper'

# The /fishing-spots directory is fragment-cached. Its key has to change
# whenever the set of listed spots (or anything the rows print) changes: a
# spot that leaves the listing without being the newest row must not keep its
# link in a cached copy. Test runs on a null store with caching off, so these
# examples switch a real store on for themselves.
RSpec.describe 'Public spots directory fragment cache', type: :request do
  around do |example|
    original_store = ActionController::Base.cache_store
    original_caching = ActionController::Base.perform_caching
    ActionController::Base.cache_store = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.perform_caching = true
    example.run
  ensure
    ActionController::Base.cache_store = original_store
    ActionController::Base.perform_caching = original_caching
  end

  let!(:older) { create(:spot, :public, name: 'Hidden Cove', state: 'Ohio', updated_at: 3.days.ago) }
  let!(:newest) { create(:spot, :public, name: 'Town Pier', state: 'Ohio', updated_at: 1.day.ago) }

  def directory
    get public_spots_path
    response.body
  end

  it 'really serves the directory from the cache' do
    directory
    writes = []
    callback = ->(*, payload) { writes << payload[:key] }
    ActiveSupport::Notifications.subscribed(callback, 'cache_write.active_support') { directory }

    expect(writes).to be_empty
    expect(response.body).to include('Hidden Cove', 'Town Pier')
  end

  describe 'a spot that leaves the listing without being the newest row' do
    before { expect(directory).to include('Hidden Cove') }

    after { expect(response.body).to include('Town Pier') }

    it 'drops a spot that was reported and hidden' do
      create(:report, reportable: older)

      expect(directory).not_to include('Hidden Cove')
    end

    it 'drops a spot that was made private' do
      older.update_columns(visibility: Spot.visibilities[:private_spot])

      expect(directory).not_to include('Hidden Cove')
    end

    it 'drops a spot that was soft-deleted' do
      older.update_columns(deleted_at: Time.current)

      expect(directory).not_to include('Hidden Cove')
    end

    it 'drops a spot that was destroyed' do
      older.destroy!

      expect(directory).not_to include('Hidden Cove')
    end

    it 'drops a spot whose owner is flagged as a smoke-test account' do
      owner = create(:user)
      older.users << owner
      expect(directory).to include('Hidden Cove')
      owner.update_columns(smoke_test: true)

      expect(directory).not_to include('Hidden Cove')
    end
  end

  it 'swaps one spot for another when the count and newest timestamp stay the same' do
    returning = create(:spot, :public, name: 'Back Channel', state: 'Ohio', updated_at: 5.days.ago)
    report = create(:report, reportable: returning)
    expect(directory).to include('Hidden Cove')
    expect(response.body).not_to include('Back Channel')

    report.destroy!
    create(:report, reportable: older)

    expect(directory).to include('Back Channel')
    expect(response.body).not_to include('Hidden Cove')
  end

  it 'lists a spot that joins the listing with an old timestamp' do
    joining = create(:spot, name: 'Late Arrival', state: 'Ohio', updated_at: 5.days.ago)
    expect(directory).not_to include('Late Arrival')

    joining.update_columns(visibility: Spot.visibilities[:public_spot], slug: 'late-arrival')

    expect(directory).to include('Late Arrival')
  end

  it 'shows a rename made without touching updated_at' do
    expect(directory).to include('Hidden Cove')

    older.update_columns(name: 'Renamed Cove')

    expect(directory).to include('Renamed Cove')
    expect(response.body).not_to include('Hidden Cove')
  end

  it 'shows a relabelled city made without touching updated_at' do
    older.update_columns(city: 'Oldtown')
    expect(directory).to include('Oldtown')

    older.update_columns(city: 'Newtown')

    expect(directory).to include('Newtown')
    expect(response.body).not_to include('Oldtown')
  end

  it 'keeps searches apart from the full directory and from each other' do
    expect(directory).to include('Hidden Cove', 'Town Pier')

    get public_spots_path, params: { q: 'Pier' }

    expect(response.body).to include('Town Pier')
    expect(response.body).not_to include('Hidden Cove')
  end
end

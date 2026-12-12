# frozen_string_literal: true

require 'rails_helper'

# A fragment `cache` call keys on a digest of its template and of every
# template that one renders. Rails finds those by reading the source for
# `render` calls, comments included: a comment that says "render this" is read
# as rendering a record called `this`, no template matches, and every digest of
# the page logs "Couldn't find template for digesting" at warn level.
RSpec.describe 'Template digests', type: :request do
  let(:log) { StringIO.new }

  around do |example|
    logger = ActionView::Base.logger
    ActionView::Base.logger = ActiveSupport::Logger.new(log)
    example.run
  ensure
    ActionView::Base.logger = logger
  end

  def digest_warnings
    log.string.lines.grep(/Couldn't find template for digesting/).map(&:strip).uniq
  end

  def templates
    root = Rails.root.join('app/views')
    Dir[root.join('**/*.html*.erb')].map do |path|
      Pathname(path).relative_path_from(root).to_s.sub(/\.html.*\z/, '')
    end.uniq
  end

  it 'finds every template that a view under app/views is read as rendering' do
    finder = ApplicationController.new.lookup_context
    templates.each { |name| ActionView::Digestor.digest(name:, format: :html, finder:) }

    expect(digest_warnings.join("\n")).to eq('')
  end

  describe 'GET /fishing-spots with fragment caching on' do
    around do |example|
      store = ActionController::Base.cache_store
      caching = ActionController::Base.perform_caching
      ActionController::Base.cache_store = ActiveSupport::Cache::MemoryStore.new
      ActionController::Base.perform_caching = true
      example.run
    ensure
      ActionController::Base.cache_store = store
      ActionController::Base.perform_caching = caching
    end

    it 'renders the cached directory without a digest warning' do
      create(:spot, :public, name: 'Town Pier', state: 'Ohio')

      get public_spots_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Town Pier')
      expect(digest_warnings.join("\n")).to eq('')
    end
  end
end

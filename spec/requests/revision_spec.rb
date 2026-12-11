# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'

# GET /up/revision tells the post-deploy gate (bin/post-deploy-check) which
# commit is answering, so an old release cannot pass for the one just shipped.
RSpec.describe 'Deployed revision', type: :request do
  let(:sha) { 'a3f1c9e07b2d4f6a8c0e1b3d5f7a9c2e4b6d8f01' }

  def with_env(values)
    original = values.to_h { |key, _| [key, ENV.fetch(key, nil)] }
    values.each { |key, value| ENV[key] = value }
    yield
  ensure
    original.each { |key, value| ENV[key] = value }
  end

  describe 'GET /up/revision' do
    it 'answers an anonymous caller with the commit the platform reports' do
      with_env('HEROKU_BUILD_COMMIT' => sha, 'HEROKU_SLUG_COMMIT' => nil) { get '/up/revision' }

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('application/json')
      expect(response.parsed_body).to eq('revision' => sha)
    end

    it 'says "unknown" when the platform reports no commit' do
      with_env('HEROKU_BUILD_COMMIT' => nil, 'HEROKU_SLUG_COMMIT' => nil) do
        allow(AppRevision).to receive(:read_file).and_return(nil)
        get '/up/revision'
      end

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('revision' => 'unknown')
    end

    it 'is never cached, sets no cookie and is kept out of search indexes' do
      get '/up/revision'

      expect(response.headers['Cache-Control']).to eq('no-store')
      expect(response.headers['X-Robots-Tag']).to eq('noindex')
      expect(response.headers['Set-Cookie']).to be_nil
      expect(Rails.public_path.join('robots.txt').read).to match(%r{^Disallow: /up$})
    end

    it 'exposes nothing but the revision' do
      with_env('HEROKU_BUILD_COMMIT' => sha) { get '/up/revision' }

      expect(response.parsed_body.keys).to eq(['revision'])
    end
  end

  describe AppRevision do
    it 'prefers the build commit, then the slug commit, then the REVISION file' do
      Dir.mktmpdir do |root|
        File.write(File.join(root, 'REVISION'), "#{'c' * 40}\n")

        expect(described_class.current(env: { 'HEROKU_BUILD_COMMIT' => 'a' * 40, 'HEROKU_SLUG_COMMIT' => 'b' * 40 },
                                       root: root)).to eq('a' * 40)
        expect(described_class.current(env: { 'HEROKU_SLUG_COMMIT' => 'b' * 40 }, root: root)).to eq('b' * 40)
        expect(described_class.current(env: {}, root: root)).to eq('c' * 40)
      end
    end

    it 'is "unknown" with no source at all' do
      Dir.mktmpdir { |root| expect(described_class.current(env: {}, root: root)).to eq('unknown') }
    end

    it 'never echoes a value that is not a commit sha' do
      Dir.mktmpdir do |root|
        File.write(File.join(root, 'REVISION'), '<script>alert(1)</script>')

        expect(described_class.current(env: { 'HEROKU_BUILD_COMMIT' => 'not a sha; rm -rf' }, root: root))
          .to eq('unknown')
      end
    end

    it 'normalises case and surrounding whitespace' do
      expect(described_class.current(env: { 'HEROKU_SLUG_COMMIT' => " ABCDEF1234\n" }, root: Dir.tmpdir))
        .to eq('abcdef1234')
    end
  end

  describe 'rake revision:write' do
    before(:all) do
      require 'rake'
      Rails.application.load_tasks if Rake::Task.tasks.empty?
    end

    let(:task) { Rake::Task['revision:write'] }
    let(:file) { Rails.root.join('REVISION') }

    around do |example|
      existing = file.file? ? file.read : nil
      example.run
    ensure
      existing ? file.write(existing) : FileUtils.rm_f(file)
    end

    before { task.reenable }

    it 'records SOURCE_VERSION for the running app to report' do
      with_env('SOURCE_VERSION' => sha) { expect { task.invoke }.to output(/REVISION: #{sha}/).to_stdout }

      expect(AppRevision.current(env: {})).to eq(sha)
    end

    it 'removes a stale file when the build names no commit' do
      file.write("#{'d' * 40}\n")

      with_env('SOURCE_VERSION' => nil) { task.invoke }

      expect(file).not_to exist
    end

    it 'runs as part of assets:precompile' do
      expect(Rake::Task['assets:precompile'].prerequisites).to include('revision:write')
    end
  end
end

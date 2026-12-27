# frozen_string_literal: true

require 'rails_helper'
require 'webmock'

# AvatarFetcher writes each persona's illustrated avatar to a committed PNG and
# attaches it during the backfill. No real network here: the avatar host is
# faked with WebMock (through BASE_URL) and files go to a temp dir.
RSpec.describe StarterFeed::AvatarFetcher do
  include WebMock::API
  include WebMock::Matchers

  let(:png) { "\x89PNG\r\n\x1A\nfake".b }
  let(:emails) { YAML.safe_load_file(described_class::DATA_DIR.join('accounts.yml')).map { |row| row.fetch('email') } }
  let(:avatar_url) { /\A#{Regexp.escape("#{described_class::BASE_URL}/#{described_class::STYLE}/png")}/o }

  around do |example|
    Dir.mktmpdir('avatars') do |dir|
      @tmp_dir = Pathname(dir)
      WebMock.enable!
      WebMock.disable_net_connect!
      example.run
    ensure
      WebMock.allow_net_connect!
      WebMock.reset!
      WebMock.disable!
    end
  end

  before { stub_const("#{described_class}::AVATARS_DIR", @tmp_dir.join('avatars')) }

  def seed_of(email) = described_class.seed_for(email)

  it 'seeds from the email, attaches only when missing, keeps files unless forced, skips failed downloads' do
    # seed_for: the local part of the email.
    expect(described_class.seed_for('jake.marsh@spot2fish.com')).to eq('jake.marsh')
    expect(described_class.path_for('jake.marsh@spot2fish.com'))
      .to eq(@tmp_dir.join('avatars/jake.marsh.png'))

    # run: the first persona's download fails (non-2xx), every other succeeds.
    failing, *working = emails
    stub_request(:get, avatar_url).to_return(status: 200, body: png)
    stub_request(:get, avatar_url).with(query: hash_including('seed' => seed_of(failing)))
                                  .to_return(status: 503, body: 'busy')

    written = described_class.run
    expect(written).to eq(working.map { |email| described_class.path_for(email) })
    expect(written).to all(satisfy { |path| path.binread == png })
    expect(described_class.path_for(failing)).not_to exist

    # A second run keeps existing files (no request for them) unless forced.
    kept = working.first
    described_class.path_for(kept).binwrite('hand-edited')
    WebMock.reset_executed_requests!
    described_class.run
    expect(described_class.path_for(kept).binread).to eq('hand-edited')
    expect(a_request(:get, avatar_url).with(query: hash_including('seed' => seed_of(kept)))).not_to have_been_made

    described_class.run(force: true)
    expect(described_class.path_for(kept).binread).to eq(png)

    # attach_to: attaches the committed PNG as a trusted house asset ...
    user = create(:user, :official, email: kept)
    described_class.attach_to(user)
    expect(user.avatar).to be_attached
    expect(user.skip_photo_moderation).to be(true)
    expect(user.avatar.blob.filename.to_s).to eq("#{seed_of(kept)}.png")

    # ... never replaces an avatar already there ...
    blob_id = user.avatar.blob.id
    described_class.attach_to(user.reload)
    expect(user.avatar.blob.id).to eq(blob_id)

    # ... and does nothing when no file exists.
    missing = create(:user, :official, email: failing)
    described_class.attach_to(missing)
    expect(missing.avatar).not_to be_attached
  end

  it 'logs what it does through the given logger' do
    stub_request(:get, avatar_url).to_return(status: 404)
    lines = []

    expect(described_class.run(logger: ->(line) { lines << line })).to eq([])
    expect(lines).to include("Fetching avatar: #{seed_of(emails.first)}")
    expect(lines).to include("  DiceBear returned 404 for #{seed_of(emails.first)}; skipping")
  end
end

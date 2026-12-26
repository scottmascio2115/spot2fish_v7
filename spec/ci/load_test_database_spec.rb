# frozen_string_literal: true

require_relative '../../script/load_test/local_database'

# The load test empties its database first, so it may only ever get one on this
# machine that is named for it.
RSpec.describe LoadTest::LocalDatabase do
  def allowed?(url, env = {}) = described_class.allowed?(url, env)

  it 'accepts a database called *load_test* on this machine' do
    ['postgres:///spot2fish_load_test', 'postgres://u:p@localhost:5432/spot2fish_load_test',
     'postgresql://127.0.0.1/load_test'].each { |url| expect(allowed?(url)).to be(true), url }
  end

  it 'refuses another host, another name and no address at all' do
    ['postgres://db.example.com/load_test', 'postgres://localhost.example.com/load_test',
     'postgres://localhost/production', 'postgres://localhost/production?x=load_test', '', nil]
      .each { |url| expect(allowed?(url)).to be(false), url.inspect }
  end

  it 'refuses options in the address, which can name another host' do
    %w[host=db.example.com hostaddr=203.0.113.9 dbname=production service=prod].each do |option|
      expect(allowed?("postgres:///load_test?#{option}")).to be(false), option
    end
  end

  it 'refuses settings outside the address that send it to another host' do
    %w[PGHOST PGHOSTADDR PGSERVICE].each do |name|
      expect(allowed?('postgres:///load_test', { name => 'db.example.com' })).to be(false), name
    end
    expect(allowed?('postgres:///load_test', { 'PGHOST' => '/var/run/postgresql' })).to be(true)
    expect(allowed?('postgres:///load_test', { 'PGHOST' => 'localhost' })).to be(true)
  end
end

# frozen_string_literal: true

require 'spec_helper'
require_relative '../../script/test_reliability/hygiene'

# The check that keeps tests from being switched off, slept through or retried
# without a written reason (bin/test-hygiene). This file is exempt from the
# check: it has to spell out the patterns the check looks for.
RSpec.describe TestReliability::Hygiene do
  def offenses(source, rules: described_class::RUBY_RULES, comment: '#')
    described_class.scan_text('spec/example_spec.rb', source, rules, comment).map(&:rule)
  end

  def js_offenses(source)
    offenses(source, rules: described_class::JS_RULES, comment: '//')
  end

  describe 'focused tests' do
    it 'refuses every way of focusing an RSpec example, with or without a comment' do
      ["fit 'x' do", "fdescribe 'x' do", "RSpec.fdescribe 'x' do", "it 'x', :focus do", "it 'x', focus: true do",
       "it 'x', :focus do # test-off: because | tracking: never"].each do |line|
        expect(offenses(line)).to eq([:focus]), line
      end
    end

    it 'refuses test.only and describe.only' do
      expect(js_offenses("test.only('x', async () => {")).to eq([:focus])
      expect(js_offenses("test.describe.only('x', () => {")).to eq([:focus])
    end
  end

  describe 'switched-off tests' do
    it 'refuses skip, pending and the x-prefixed forms without a reason' do
      ["xit 'x' do", "xdescribe 'x' do", "  skip 'later'", '  skip', "  pending 'fix me'", "it 'x', :skip do",
       "it 'x', skip: 'later' do", "it 'x', pending: true do"].each do |line|
        expect(offenses(line)).to eq([:'test-off']), line
      end
    end

    it 'refuses test.skip, test.fixme and describe.skip without a reason' do
      ["test.skip('x', async () => {", 'test.skip(!enabled, "off");', "test.fixme('x', async () => {",
       "test.describe.skip('x', () => {", "it.skip('x', () => {"].each do |line|
        expect(js_offenses(line)).to eq([:'test-off']), line
      end
    end

    it 'accepts one with a reason and a tracking note, on the line or directly above' do
      above = "# test-off: needs a Redis server |\n# tracking: runtime-smoke.yml runs it\nskip 'no redis'"
      inline = "skip 'no redis' # test-off: needs a Redis server | tracking: runtime-smoke.yml runs it"

      expect(offenses(above)).to be_empty
      expect(offenses(inline)).to be_empty
    end

    it 'refuses a reason with no tracking note, and a reason that is not directly above' do
      expect(offenses("skip 'no redis' # test-off: needs a Redis server")).to eq([:'test-off'])
      expect(offenses("# test-off: a | tracking: b\n\nskip 'no redis'")).to eq([:'test-off'])
    end

    it 'does not mistake other words for a skip' do
      ['skip_confirmation!', 'user.skip_photo_moderation = true', "expect(page).to have_text('skip')",
       '# skip this', 'pending_count = 3', 'let(:skip) { 1 }'].each do |line|
        expect(offenses(line)).to be_empty, line
      end
    end
  end

  describe 'fixed sleeps' do
    it 'refuses sleep and waitForTimeout without a reason and accepts them with one' do
      expect(offenses('  sleep 0.2')).to eq([:sleep])
      expect(offenses('  sleep(1)')).to eq([:sleep])
      expect(js_offenses('await page.waitForTimeout(400);')).to eq([:sleep])
      expect(offenses('  sleep 0.05 # sleep-ok: poll interval of a bounded wait')).to be_empty
      expect(js_offenses("// sleep-ok: the wait is the point\nawait page.waitForTimeout(4_500);")).to be_empty
    end
  end

  describe 'retries' do
    it 'refuses a retry without a reason and accepts one with it' do
      expect(offenses('  retry')).to eq([:retry])
      expect(offenses("it 'x', retry: 3 do")).to eq([:retry])
      expect(js_offenses('  retries: 2,')).to eq([:retry])
      expect(js_offenses('  retries: 0,')).to be_empty
      expect(js_offenses("  // retry-ok: crosses the public internet\n  retries: deployed ? 1 : 0,")).to be_empty
      expect(offenses('-retry-tests-on-failure -test-iterations 2 \\', rules: described_class::CONFIG_RULES))
        .to eq([:retry])
    end
  end

  describe 'fixed order' do
    it 'refuses taking the suite off random order' do
      expect(offenses('config.order = :defined')).to eq([:order])
      expect(offenses("describe 'x', order: :defined do")).to eq([:order])
      expect(offenses('config.order = :random')).to be_empty
    end
  end

  it 'finds nothing to object to in this repository' do
    root = File.expand_path('../..', __dir__)

    expect(described_class.scan(root).map(&:to_s)).to be_empty
  end
end

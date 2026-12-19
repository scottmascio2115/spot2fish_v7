# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'stringio'
require 'tmpdir'
require_relative '../../script/agent_loop/catch_up'

RSpec.describe AgentLoop::CatchUp do
  let(:repo) { Dir.mktmpdir }
  let(:map) { (1..40).map { |i| "feature_#{i}:\n  summary: f#{i}\n" }.join }
  let(:card_change) { { 'app/a.rb' => "a2\n", 'docs/app_map.yml' => map.sub("f3\n", "f3\n  notes: card\n") } }

  after { FileUtils.rm_rf(repo) }

  def git(*args)
    out = IO.popen(['git', '-C', repo, '-c', 'user.name=t', '-c', 'user.email=t@example.com', *args],
                   err: File::NULL, &:read)
    [out.strip, Process.last_status.success?]
  end

  def write(files)
    files.each do |path, text|
      FileUtils.mkdir_p(File.dirname(File.join(repo, path)))
      File.write(File.join(repo, path), text)
    end
  end

  def commit(files, message = 'c')
    write(files)
    git('add', '-A')
    git('commit', '-qm', message)
    git('rev-parse', 'HEAD').first
  end

  # old base -> card branch (old head); main moves on (new main); the card
  # branch merges main (new head). Returns the four shas.
  def build_history(card:, main:, merge_edit: nil)
    git('init', '-q', '-b', 'main')
    base = commit('docs/app_map.yml' => map, 'app/a.rb' => "a\n", 'app/b.rb' => "b\n")
    git('checkout', '-qb', 'card')
    old_head = commit(card)
    git('checkout', '-q', 'main')
    new_main = commit(main)
    git('checkout', '-q', 'card')
    merge_main
    commit(merge_edit, 'tweak') if merge_edit
    { old_base: base, old_head: old_head, new_main: new_main, new_head: git('rev-parse', 'HEAD').first, repo: repo }
  end

  # A conflicted merge is finished the way a careless resolver would: take main.
  def merge_main
    return if git('merge', '-q', '--no-edit', 'main').last

    git('checkout', '--theirs', '.')
    git('add', '-A')
    git('commit', '-qm', 'resolve')
  end

  it 'is clean when main only changed other files and other parts of the app map' do
    main = { 'app/b.rb' => "b2\n", 'docs/app_map.yml' => map.sub("f38\n", "f38\n  notes: main\n") }
    shas = build_history(card: card_change, main: main)
    result = described_class.new(**shas).call
    expect(result['verdict']).to eq('clean'), result['reasons'].inspect
    expect(result['registries_on_both_sides']).to eq(['docs/app_map.yml'])
  end

  it 'is not clean when main changed a file the card changes' do
    shas = build_history(card: card_change, main: { 'app/a.rb' => "a\nmore\n" })
    result = described_class.new(**shas).call
    expect(result['verdict']).to eq('not_clean')
    expect(result['reasons'].join).to include("main changed app/a.rb, which the card's diff touches")
  end

  it 'is not clean when the merge was edited by hand' do
    shas = build_history(card: card_change, main: { 'app/b.rb' => "b2\n" }, merge_edit: { 'app/c.rb' => "c\n" })
    result = described_class.new(**shas).call
    expect(result['verdict']).to eq('not_clean')
    expect(result['reasons'].join).to include('differs from a plain merge', 'app/c.rb')
  end

  it 'is not clean when the merge conflicts' do
    shas = build_history(card: card_change, main: { 'docs/app_map.yml' => map.sub("f3\n", "f3\n  notes: main\n") })
    result = described_class.new(**shas).call
    expect(result['verdict']).to eq('not_clean')
    expect(result['reasons'].join).to include('conflicts')
  end

  describe '.cli' do
    it 'prints the verdict and exits 0 for clean, 1 for not clean, 2 for bad usage' do
      clean = build_history(card: card_change, main: { 'app/b.rb' => "b2\n" })
      args = ['--old-base', clean[:old_base], '--old-head', clean[:old_head], '--new-main', clean[:new_main],
              '--new-head', clean[:new_head], '--repo', repo]
      out = StringIO.new
      expect(described_class.cli(args, out: out)).to eq(0)
      expect(out.string).to start_with('Catch-up: clean')
      json = StringIO.new
      expect(described_class.cli(args.map { |a| a == clean[:new_head] ? clean[:old_head] : a } + ['--json'],
                                 out: json)).to eq(1)
      expect(JSON.parse(json.string)['verdict']).to eq('not_clean')
      expect { expect(described_class.cli(%w[--old-base x], out: out)).to eq(2) }.to output(/usage/).to_stderr
    end
  end
end

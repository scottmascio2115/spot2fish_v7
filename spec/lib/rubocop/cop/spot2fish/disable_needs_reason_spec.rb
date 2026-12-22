# frozen_string_literal: true

require 'open3'
require 'yaml'
require_relative 'cop_helper'

RSpec.describe RuboCop::Cop::Spot2fish::DisableNeedsReason, :config do
  let(:msg) do
    'Add `-- <why this is safe>` on the same line (three words or more), ' \
      'so the exemption can be re-checked when the code changes.'
  end

  it 'flags a trailing disable with no reason' do
    expect_offense(<<~RUBY)
      def build(a, b) # rubocop:disable Metrics/AbcSize
                      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ #{msg}
      end
    RUBY
  end

  it 'flags a standalone disable with no reason' do
    expect_offense(<<~RUBY)
      # rubocop:disable Metrics/MethodLength
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ #{msg}
      def build; end
      # rubocop:enable Metrics/MethodLength
    RUBY
  end

  it 'flags a todo with no reason' do
    expect_offense(<<~RUBY)
      def build; end # rubocop:todo Metrics/AbcSize
                     ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ #{msg}
      # rubocop:todo-next Style/Foo
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ #{msg}
      def other; end
    RUBY
  end

  it 'flags a directive that follows other text in the same comment' do
    expect_offense(<<~RUBY)
      a = 1 # keeps the old name -- see the job # rubocop:disable Naming/Foo
            ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ #{msg}
    RUBY
  end

  it 'flags a reason of fewer than three words' do
    expect_offense(<<~RUBY)
      a = 1 # rubocop:disable Style/Foo -- ok
            ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ #{msg}
      b = 2 # rubocop:disable Style/Foo -- fine here
            ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ #{msg}
      c = 3 # rubocop:disable Style/Foo --
            ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ #{msg}
    RUBY
  end

  it 'accepts a disable with a reason' do
    expect_no_offenses(<<~RUBY)
      def build(a, b) # rubocop:disable Metrics/AbcSize -- one fixture, built in one place
      end
      # rubocop:todo Style/Foo -- the caller owns the record
      #rubocop:disable Style/Foo -- spacing is allowed too
    RUBY
  end

  it 'accepts a reason of exactly three words' do
    expect_no_offenses(<<~RUBY)
      a = 1 # rubocop:disable Style/Foo -- generated lookup table
    RUBY
  end

  it 'flags disable-next and a spaced directive marker with no reason' do
    expect_offense(<<~RUBY)
      # rubocop:disable-next Style/Foo
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ #{msg}
      a = 1
      b = 2 # rubocop : disable Style/Foo
            ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ #{msg}
    RUBY
  end

  it 'needs a space on both sides of the separator' do
    expect_offense(<<~RUBY)
      a = 1 # rubocop:disable Style/Foo --generated lookup table
            ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ #{msg}
    RUBY
  end

  it 'accepts several cops with one reason' do
    expect_no_offenses(<<~RUBY)
      def build # rubocop:disable Metrics/AbcSize, Metrics/MethodLength -- builds the fixture in one place
      end
    RUBY
  end

  it 'ignores rubocop:enable' do
    expect_no_offenses(<<~RUBY)
      # rubocop:disable Style/Foo -- the generated table is long
      a = 1
      # rubocop:enable Style/Foo
    RUBY
  end

  it 'ignores directive text inside a string' do
    expect_no_offenses(<<~RUBY)
      line = '# rubocop:disable Metrics/AbcSize'
      text = <<~TXT
        # rubocop:disable Metrics/AbcSize
      TXT
      # A comment that mentions `rubocop:disable` in passing is not a directive.
    RUBY
  end

  it 'flags a disable whose reason is on the line above' do
    expect_offense(<<~RUBY)
      # Safe: viewable_by? on the next line refuses a spot the user cannot see.
      Spot.find(params[:spot_id]) # rubocop:disable Spot2fish/UnscopedParamsFinder
                                  ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ #{msg}
    RUBY
  end

  describe 'in this repository' do
    let(:root) { File.expand_path('../../../../..', __dir__) }

    it 'is enabled for every Ruby file in the repository' do
      repo_config = RuboCop::ConfigLoader.load_file(File.join(root, '.rubocop.yml'))
      cop = described_class.new(repo_config)

      # Registered on purpose, not just picked up as a new cop: a later
      # `NewCops: disable` must not switch it off.
      written = YAML.safe_load_file(File.join(root, '.rubocop.yml'), aliases: true)
      expect(written[described_class.cop_name]).to eq('Enabled' => true)
      expect(repo_config.for_cop(described_class.cop_name)).to include('Enabled' => true)
      expect(repo_config.for_cop(described_class.cop_name)).not_to have_key('Include')
      %w[app/x.rb spec/x_spec.rb script/x.rb lib/tasks/x.rake bin/x].each do |path|
        expect(cop.relevant_file?(File.join(root, path))).to be(true), "#{path} is not inspected by the cop"
      end
    end

    it 'is not disabled anywhere in the repository' do
      files, status = Open3.capture2('git', '-C', root, 'ls-files', '*.rb', '*.rake', '*.builder', 'bin/*')
      expect(status).to be_success

      switched_off = files.split("\n").flat_map { |path| directives_switching_off_the_cop(File.join(root, path)) }

      expect(switched_off).to be_empty
    end

    def directives_switching_off_the_cop(path)
      source = ruby_with_directives(path)
      return [] unless source

      RuboCop::ProcessedSource.new(source, RUBY_VERSION.to_f, path).comments.filter_map do |comment|
        directive = RuboCop::DirectiveComment.new(comment)
        "#{path}:#{comment.loc.line} #{comment.text}" if switches_off_the_cop?(directive)
      end
    end

    # bin/ also holds shell scripts; only Ruby files that mention a directive are parsed.
    def ruby_with_directives(path)
      source = File.read(path)
      return unless source.match?(/rubocop\s*:/)
      return if path.include?('/bin/') && !source.lines.first.to_s.include?('ruby')

      source
    end

    def switches_off_the_cop?(directive)
      names = [described_class.cop_name, described_class.department.to_s]
      return directive.all_cops? || directive.raw_cop_names.intersect?(names) if directive.disabled?

      (directive.push? || directive.next?) && directive.signed_args.fetch('-', []).intersect?(names)
    end
  end
end

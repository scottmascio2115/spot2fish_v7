# frozen_string_literal: true

require 'prism'
require 'yaml'

module AgentLoop
  # Mutation testing for the highest-risk files (bin/mutation-test).
  #
  # Coverage says a line ran; it does not say a test would fail if the line were
  # wrong. A mutant is the file with one small, deliberate fault (a flipped
  # comparison, a negated condition, a removed guard, a limit off by one). The
  # specs named for the file are run against each mutant: if they still pass,
  # the mutant "survived" and nothing in the suite would have noticed that
  # fault. Every survivor must be killed by a new spec, or listed in
  # config/mutation.yml with the reason it cannot change behaviour.
  #
  # This file finds the mutants (Mutator), reads the subject list (Config) and
  # writes the summary (Report). script/agent_loop/mutation_runner.rb runs them.
  module Mutation
    # One fault: replace source[from...to] with `replacement`.
    Mutant = Struct.new(:id, :line, :operator, :from, :to, :replacement, :original, keyword_init: true) do
      def apply(source)
        bytes = source.b
        (bytes[0...from] + replacement.b + bytes[to..]).force_encoding(Encoding::UTF_8)
      end
    end

    # Walks a file's syntax tree and proposes every fault the operators below
    # know how to make. Ids name the enclosing method, scope or constant and the
    # change itself, never a line number, so they survive unrelated edits.
    class Mutator < Prism::Visitor
      COMPARISONS = { :== => '!=', :!= => '==', :< => '<=', :<= => '<', :> => '>=', :>= => '>' }.freeze
      EXITS = [Prism::ReturnNode, Prism::NextNode, Prism::BreakNode].freeze
      # Dropping these cannot change what the code decides, so no spec could
      # (or should) notice: a frozen copy behaves like the original; ActiveRecord
      # reads a record given as a condition as its id; `includes`, `preload` and
      # `loaded?` only choose between running a query and reading what is
      # already in memory; `present?` on a record or nil is its truthiness; and
      # `to_f`, `to_i`, `to_s`, `to_a` are coercions of values already of that
      # type in every caller a spec can reach (the unusual input they guard
      # against is covered by its own example, not by a mutant).
      UNDROPPABLE = %i[freeze id includes preload loaded? present? to_f to_i to_s to_a].freeze
      PLAIN_METHOD = /\A[a-z_]\w*[?!]?\z/

      def self.mutants(source)
        result = Prism.parse(source)
        raise ArgumentError, "cannot parse source: #{result.errors.first&.message}" unless result.success?

        mutator = new(source)
        result.value.accept(mutator)
        mutator.mutants.select { |mutant| Prism.parse(mutant.apply(source)).success? }
      end

      attr_reader :mutants

      def initialize(source)
        super()
        @source = source.b
        @scopes = ['(class body)']
        @mutants = []
        @seen = Hash.new(0)
      end

      def visit_def_node(node)
        within("#{node.receiver ? '.' : '#'}#{node.name}") { super }
      end

      def visit_constant_write_node(node)
        within(node.name.to_s) { super }
      end

      def visit_call_node(node)
        return within("scope :#{node.arguments.arguments.first.unescaped}") { super } if scope_definition?(node)

        comparison(node)
        drop_call(node)
        super
      end

      def visit_if_node(node)
        conditional(node)
        super
      end

      def visit_unless_node(node)
        conditional(node)
        super
      end

      def visit_while_node(node)
        negate(node.predicate)
        super
      end

      def visit_until_node(node)
        negate(node.predicate)
        super
      end

      def visit_and_node(node)
        logical(node, '||', 'or')
        super
      end

      def visit_or_node(node)
        logical(node, '&&', 'and')
        super
      end

      def visit_integer_node(node)
        [node.value + 1, node.value - 1].each do |value|
          add('change number', node.location, value.to_s, "#{text(node.location)} -> #{value}")
        end
        super
      end

      def visit_true_node(node)
        add('flip boolean', node.location, 'false', 'true -> false')
        super
      end

      def visit_false_node(node)
        add('flip boolean', node.location, 'true', 'false -> true')
        super
      end

      private

      def within(scope)
        @scopes.push(scope)
        yield
      ensure
        @scopes.pop
      end

      def scope_definition?(node)
        node.name == :scope && node.receiver.nil? && node.arguments&.arguments&.first.is_a?(Prism::SymbolNode)
      end

      def comparison(node)
        swap = COMPARISONS[node.name]
        return unless swap && node.receiver && node.arguments&.arguments&.size == 1 && node.message_loc

        add('flip comparison', node.message_loc, swap, "`#{text(node.location)}`: #{node.name} -> #{swap}")
      end

      # `a.b.c` -> `a.b`: would a test notice the last link of the chain gone?
      # Constant receivers are left alone (`Report.where` -> `Report` only crashes).
      def drop_call(node)
        receiver = node.receiver
        return if receiver.nil? || !PLAIN_METHOD.match?(node.name.to_s) || UNDROPPABLE.include?(node.name)
        return if receiver.is_a?(Prism::ConstantReadNode) || receiver.is_a?(Prism::ConstantPathNode)

        add('drop call', node.location, text(receiver.location), "`#{text(node.location)}`: drop `.#{node.name}`")
      end

      def conditional(node)
        negate(node.predicate)
        remove_guard(node)
      end

      def negate(predicate)
        add('negate condition', predicate.location, "!(#{text(predicate.location)})", "`#{text(predicate.location)}`")
      end

      # `return x if y`, `raise Z unless y`, `next if y`: delete the whole guard.
      def remove_guard(node)
        body = node.statements&.body
        return unless body&.size == 1 && guard_exit?(body.first)
        return if node.is_a?(Prism::IfNode) ? node.subsequent : node.else_clause

        add('remove guard', node.location, 'nil', "`#{text(node.location)}`")
      end

      def guard_exit?(node)
        EXITS.any? do |type|
          node.is_a?(type)
        end || (node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == :raise)
      end

      def logical(node, symbol, word)
        operator = text(node.operator_loc)
        swapped = operator.match?(/\A\w/) ? word : symbol
        whole = text(node.location)
        add('swap and/or', node.operator_loc, swapped, "`#{whole}`: #{operator} -> #{swapped}")
        add('keep left operand', node.location, text(node.left.location), "`#{whole}`: keep only the left side")
        add('keep right operand', node.location, text(node.right.location), "`#{whole}`: keep only the right side")
      end

      def text(location)
        @source[location.start_offset...location.end_offset].force_encoding(Encoding::UTF_8)
      end

      def add(operator, location, replacement, detail)
        id = "#{@scopes.last}: #{operator}: #{detail.gsub(/\s+/, ' ')}"
        count = (@seen[id] += 1)
        id = "#{id} (##{count})" if count > 1
        @mutants << Mutant.new(id:, operator:, line: location.start_line, from: location.start_offset,
                               to: location.end_offset, replacement:, original: text(location))
      end
    end

    # A file to mutate, the specs that must kill its mutants, and the mutants
    # accepted as equivalent (id => reason).
    Subject = Struct.new(:name, :file, :specs, :only, :equivalent, keyword_init: true) do
      def mutants(source)
        all = Mutator.mutants(source)
        only.empty? ? all : all.select { |mutant| only.any? { |scope| mutant.id.start_with?("#{scope}: ") } }
      end
    end

    # config/mutation.yml.
    module Config
      module_function

      def load(path)
        parse(YAML.safe_load_file(path))
      end

      def parse(data)
        data.fetch('subjects').map do |entry|
          Subject.new(name: entry.fetch('name'), file: entry.fetch('file'), specs: Array(entry.fetch('specs')),
                      only: Array(entry['only']), equivalent: equivalent(entry))
        end
      end

      def equivalent(entry)
        Array(entry['equivalent']).to_h do |item|
          reason = item['reason'].to_s.strip
          if reason.empty?
            raise ArgumentError,
                  "#{entry['file']}: equivalent mutant #{item['mutant'].inspect} needs a reason"
          end

          [item.fetch('mutant'), reason]
        end
      end
    end

    # What happened to one mutant. status: :killed, :timeout (counts as killed),
    # :survived, :equivalent (survived and listed) or :stale (listed as
    # equivalent but a spec now kills it, or no such mutant exists any more).
    Outcome = Struct.new(:subject, :mutant_id, :line, :status, :reason, keyword_init: true)

    # The Markdown summary and the pass/fail decision.
    class Report
      KILLED = %i[killed timeout].freeze
      # Equivalent mutants are left out of the score: nothing could kill them.
      COUNTED = %i[killed timeout survived].freeze

      def initialize(outcomes, unfinished: 0, notes: [])
        @outcomes = outcomes
        @unfinished = unfinished
        @notes = notes
      end

      def survivors = @outcomes.select { |outcome| outcome.status == :survived }
      def stale = @outcomes.select { |outcome| outcome.status == :stale }
      def failed? = survivors.any? || stale.any? || @unfinished.positive?

      def score(outcomes)
        killed = outcomes.count { |outcome| KILLED.include?(outcome.status) }
        counted = outcomes.count { |outcome| COUNTED.include?(outcome.status) }
        counted.zero? ? 100.0 : killed * 100.0 / counted
      end

      def to_markdown
        ['## Mutation testing (critical files)', '', verdict, '', *@notes, *table,
         *survivor_list, *stale_list, *equivalent_list,
         *(failed? ? how_to_fix : [])].join("\n")
      end

      private

      def verdict
        return "**FAILED: stopped at the time limit with #{@unfinished} mutant(s) not run.**" if @unfinished.positive?
        if failed?
          return "**FAILED: #{survivors.size} surviving mutant(s), " \
                 "#{stale.size} stale entr(y/ies) in the equivalent list.**"
        end

        "ok: every mutant is killed or listed as equivalent. Score #{format('%.1f', score(@outcomes))}%."
      end

      def table
        rows = @outcomes.group_by(&:subject).map do |subject, outcomes|
          counts = outcomes.group_by(&:status).transform_values(&:size)
          "| #{subject.name} | `#{subject.file}` | #{outcomes.size} | #{counts.fetch(:killed,
                                                                                     0) + counts.fetch(:timeout,
                                                                                                       0)} | " \
            "#{counts.fetch(:survived, 0)} | #{counts.fetch(:equivalent, 0)} | #{format('%.1f', score(outcomes))}% |"
        end
        ['| Subject | File | Mutants | Killed | Survived | Equivalent | Score |',
         '| :-- | :-- | --: | --: | --: | --: | --: |', *rows, '']
      end

      def survivor_list
        return [] if survivors.empty?

        ['### Surviving mutants (no spec fails when the code is changed like this)', '',
         *survivors.map { |outcome| "- `#{outcome.subject.file}:#{outcome.line}` #{code(outcome.mutant_id)}" }, '']
      end

      def stale_list
        return [] if stale.empty?

        ['### Stale entries in the equivalent list (remove them from config/mutation.yml)', '',
         *stale.map { |outcome| "- `#{outcome.subject.file}` #{code(outcome.mutant_id)}: #{outcome.reason}" }, '']
      end

      def equivalent_list
        listed = @outcomes.select { |outcome| outcome.status == :equivalent }
        return [] if listed.empty?

        ['### Accepted as equivalent (survive by design; each has a reason)', '',
         *listed.map do |outcome|
           "- `#{outcome.subject.file}:#{outcome.line}` #{code(outcome.mutant_id)}: #{outcome.reason}"
         end, '']
      end

      def code(text) = "`#{text.tr('`', "'")}`"

      # What the author of a failing pull request needs, ready to paste: the
      # command for each file with a survivor, the spec files a killing
      # example belongs in, and the ids spelled as `--mutant` and the
      # equivalent list expect them (the list above swaps their backticks).
      def how_to_fix
        ['### How to fix', '',
         'For each surviving mutant, write the spec that fails when the code is changed that way, in one of the ' \
         'spec files listed for the subject in `config/mutation.yml`. Only when the change cannot alter behaviour ' \
         '(it is equivalent) add it to that subject\'s `equivalent` list with the reason.', '',
         *survivors.group_by(&:subject).flat_map { |subject, outcomes| fix_block(subject, outcomes) },
         'One mutant only: add `--mutant "<id>"` (the id as above, or as printed in the block). ' \
         'Print the mutants without running them: add `--list`.', '']
      end

      def fix_block(subject, outcomes)
        ["`#{subject.file}`: add the examples to #{subject.specs.map { |spec| "`#{spec}`" }.join(', ')}, then", '',
         '```', "bin/mutation-test --subject #{subject.file}",
         *outcomes.map { |outcome| "#   line #{outcome.line}  #{outcome.mutant_id}" }, '```', '']
      end
    end
  end
end

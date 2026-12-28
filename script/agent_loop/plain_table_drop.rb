# frozen_string_literal: true

require 'prism'

module AgentLoop
  # Reads a migration file and names the one table it drops, when that drop is
  # all the file does on the way up. Anything it does not recognise, and a file
  # that does not parse, gives nil. It lists what is allowed, never what is not:
  # a drop's name proves little once other code can rename tables or override a
  # method first.
  #
  # Allowed: one class inheriting from ActiveRecord::Migration[x.y] that holds
  # `include DbIntegrity::SafeConstraints`, `disable_ddl_transaction!`, `down`
  # (it only runs on a rollback) and one `up`, whose only statement is
  # `drop_table :<table>`, with or without `if_exists: true`, on its own or in a
  # bare `with_lock_retries` block.
  module PlainTableDrop
    SUPERCLASS = /\AActiveRecord::Migration\[\d+\.\d+\]\z/
    CLASS_LINES = ['include DbIntegrity::SafeConstraints', 'disable_ddl_transaction!'].freeze
    ARGS = /(?::(?<table>\w+)|"(?<table>\w+)"|'(?<table>\w+)')(?:,[ \t]*if_exists:[ \t]*true)?/
    DROP = /\Adrop_table(?:[ \t]+#{ARGS}|\(#{ARGS}\))\z/

    module_function

    def table(source)
      parsed = Prism.parse(source)
      return unless parsed.success?

      up = only_up(sole(parsed.value.statements))
      statement = up && unwrap(sole(up.body))
      statement && DROP.match(statement.slice)&.named_captures&.fetch('table')
    end

    # The `up` of a plain migration class that defines nothing else.
    def only_up(klass)
      return unless klass.is_a?(Prism::ClassNode) && klass.constant_path.is_a?(Prism::ConstantReadNode) &&
                    klass.superclass && SUPERCLASS.match?(klass.superclass.slice) &&
                    klass.body.is_a?(Prism::StatementsNode)

      rest = klass.body.body.reject { |node| CLASS_LINES.include?(node.slice) || plain_method?(node, :down) }
      rest.first if rest.one? && plain_method?(rest.first, :up)
    end

    def plain_method?(node, name)
      node.is_a?(Prism::DefNode) && node.name == name && node.receiver.nil? && node.parameters.nil?
    end

    # The statement inside `with_lock_retries { ... }`, or the statement itself.
    def unwrap(node)
      return node unless node.is_a?(Prism::CallNode) && node.name == :with_lock_retries

      block = node.block
      return unless node.receiver.nil? && node.arguments.nil? && block.is_a?(Prism::BlockNode) && block.parameters.nil?

      sole(block.body)
    end

    # The only statement of a body; nil for several, none, or a `rescue`.
    def sole(body)
      body.body.first if body.is_a?(Prism::StatementsNode) && body.body.one?
    end
  end
end

# frozen_string_literal: true

require 'yaml'

module AgentLoop
  # The table drops Scott approved (approved_table_drops.yml), read by the
  # migration guard. An entry that is incomplete or malformed approves nothing,
  # and so does a list that does not parse.
  module ApprovedTableDrops
    PATH = 'script/agent_loop/approved_table_drops.yml'
    FIELDS = {
      'migration' => %r{\Adb/migrate/\d+_\w+\.rb\z},
      'table' => /\A\w+\z/,
      'date' => /\A\d{4}-\d{2}-\d{2}\z/,
      'scott' => /\S/
    }.freeze

    module_function

    def parse(text)
      data = YAML.safe_load(text.to_s)
      entries = data.is_a?(Hash) ? data['approved'] : nil
      entries.is_a?(Array) ? entries.select { |e| complete?(e) } : []
    rescue Psych::Exception
      []
    end

    def complete?(entry)
      entry.is_a?(Hash) && FIELDS.all? { |name, format| entry[name].is_a?(String) && format.match?(entry[name]) }
    end
  end
end

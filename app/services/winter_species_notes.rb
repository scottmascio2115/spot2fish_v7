# frozen_string_literal: true

# Hand-written cold-water and ice advice for public species pages
# (fish/_winter), from db/data/fish_winter.yml. File-only: the file is read
# once per process and kept frozen, so showing a note costs no query. Each
# entry also lists the agency or university pages it was written from
# (`sources`); those are for reviewers and specs and are not exposed here.
module WinterSpeciesNotes
  PATH = Rails.root.join('db/data/fish_winter.yml')
  SETTINGS = %w[ice cold_water].freeze

  Note = Data.define(:name, :setting, :text)

  module_function

  # The note for a catalog fish, or nil when it has none.
  def for(fish)
    by_name[fish&.name]
  end

  def all = by_name.values.freeze

  def names = by_name.keys

  # Forget the parsed file (specs that swap its contents).
  def reset!
    @by_name = nil
  end

  def by_name
    @by_name ||= YAML.safe_load_file(PATH).to_h { |entry| [entry.fetch('name'), note_from(entry)] }.freeze
  end

  def note_from(entry)
    entry.fetch('sources') # required in the file, never shown
    setting = entry.fetch('setting')
    unless SETTINGS.include?(setting)
      raise ArgumentError, "unknown winter setting #{setting.inspect} for #{entry['name']}"
    end

    Note.new(name: entry.fetch('name'), setting: setting, text: entry.fetch('text')).freeze
  end
  private_class_method :by_name, :note_from
end

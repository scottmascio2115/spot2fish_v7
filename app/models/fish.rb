# frozen_string_literal: true

# A fish species in the reference catalog anglers pick from when logging a
# catch. Seeded/admin-managed rather than user-created (see db/seeds).
class Fish < ApplicationRecord
  # "fish" is uncountable in Rails' inflector, so the derived table name would be
  # "fish"; the table is actually "fishes".
  self.table_name = 'fishes'

  has_many :catches, dependent: :restrict_with_error

  # String-backed to match the existing `water_type` string column.
  enum :water_type, { freshwater: 'freshwater', saltwater: 'saltwater', both: 'both' }, validate: { allow_nil: true }

  validates :name, presence: true, uniqueness: true

  scope :ordered, -> { order(:name) }

  # Species pages live at /fish/:slug. Names are unique, so a parameterized name
  # is a stable, unique slug with no extra column. The catalog is tiny (~52), so
  # the reverse lookup is an in-Ruby scan rather than a query.
  def slug
    name.parameterize
  end

  def self.find_by_slug!(slug)
    ordered.find { |fish| fish.slug == slug } || raise(ActiveRecord::RecordNotFound)
  end
end

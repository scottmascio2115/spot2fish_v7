# frozen_string_literal: true

# A trophy is the record-holding catch for a (species, category) pair — either
# the longest or the heaviest eligible catch of that fish (see TrophyAwarder for
# eligibility + tiebreak rules). Like other feed-visible content it is
# commentable and reportable (auto-hidden the moment it's flagged).
#
# Privacy: a trophy may be won by a catch tied to a PRIVATE spot. The trophy
# still displays, but `public_spot?` is false and the UI must redact the spot's
# name/location (DESIGN DECISION 3) — never read `spot` directly in a view
# without gating on `public_spot?`.
class Trophy < ApplicationRecord
  include Reportable

  # Measured value lives on the catch; units mirror Catch::LENGTH_UNIT /
  # WEIGHT_UNIT (inches / pounds).
  # `scopes: false` — a "length" class scope would shadow ActiveRecord::Relation#length.
  # The `length?`/`weight?` instance predicates are still generated.
  enum :category, { length: 0, weight: 1 }, scopes: false

  belongs_to :fish
  belongs_to :catch
  has_many :comments, as: :commentable, dependent: :destroy
  has_many :likes, as: :likeable, dependent: :destroy

  validates :category, presence: true
  validates :fish_id, uniqueness: { scope: :category }

  delegate :user, to: :catch, prefix: false, allow_nil: false
  delegate :spot, to: :catch
  alias angler user

  scope :ordered, -> { joins(:fish).order('fishes.name ASC', category: :asc) }

  # A trophy card is its winning catch (photo, angler, measurement), so it is
  # hidden while EITHER the trophy itself or that catch has a pending report.
  # Overrides Reportable's scope/predicate so every trophy surface (case, feed,
  # profile, likes) inherits the rule.
  scope :not_under_review, lambda {
    pending = Report.where(status: :pending)
    where.not(id: pending.where(reportable_type: 'Trophy').select(:reportable_id))
         .where.not(catch_id: pending.where(reportable_type: 'Catch').select(:reportable_id))
  }

  def under_review?
    # One query covering both the trophy's and the catch's reports.
    !self.class.not_under_review.exists?(id)
  end

  # The measured value that earned this trophy (length for a length trophy,
  # weight for a weight trophy).
  def value
    length? ? catch.length : catch.weight
  end

  def unit
    length? ? Catch::LENGTH_UNIT : Catch::WEIGHT_UNIT
  end

  # True only when the winning catch's spot is publicly visible. Views gate the
  # spot name/coords on this; otherwise they render the redacted placeholder.
  def public_spot?
    spot&.public_spot? || false
  end
end

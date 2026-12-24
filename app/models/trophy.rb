# frozen_string_literal: true

# A trophy is the record-holding catch for a (species, category) pair — either
# the longest or the heaviest eligible catch of that fish (see TrophyAwarder for
# eligibility + tiebreak rules). Like other feed-visible content it is
# commentable and reportable (auto-hidden the moment it's flagged).
#
# Privacy: only a PUBLIC catch can hold a trophy (TrophyAwarder enforces it and
# re-awards the moment a catch is made private). `visible` / `viewable_by?`
# repeat the rule on the read side, so a row that predates the rule, or one left
# behind by a callback-skipping write, still never reaches another angler.
#
# A trophy may be won by a catch tied to a PRIVATE spot. The trophy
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

  # Trophies whose winning catch is public — the only ones anyone but the
  # catch's owner may see.
  scope :held_by_public_catch, -> { where(catch_id: Catch.shared_publicly.select(:id)) }

  # What every list surface (trophy case, feed, profile) reads from.
  scope :visible, -> { not_under_review.held_by_public_catch }

  # Mirrors Catch#viewable_by?: the likes, comments and reports controllers all
  # consult this, so nobody can interact with a trophy they may not see.
  delegate :viewable_by?, to: :catch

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

  # Moderation removal. Destroying the row alone is not enough: TrophyAwarder
  # derives trophies from catches, so the same catch would win again on the
  # next save of any catch of this species. Instead the winning catch is
  # tombstoned (it stays in the angler's logbook but can no longer hold a
  # trophy), this trophy and its reports/comments/likes go, and the species is
  # re-awarded so the next eligible catch, if any, takes the record.
  def revoke!
    transaction do
      winner = self.catch
      destroy!
      winner.update_column(:trophy_revoked_at, Time.current)
      TrophyAwarder.reevaluate_for(winner.fish_id)
    end
  end

  # True only when the winning catch's spot is publicly visible and has no
  # pending report (a reported spot is hidden everywhere else until reviewed).
  # Views gate the spot name/coords on this; otherwise they render the
  # redacted placeholder. List surfaces preload `catch: { spot: :reports }` so
  # the review check reads memory instead of querying once per card.
  def public_spot?
    return false unless spot&.public_spot?

    !spot_under_review?
  end

  private

  def spot_under_review?
    reports = spot.reports
    reports.loaded? ? reports.any?(&:pending?) : spot.under_review?
  end
end

# frozen_string_literal: true

# The one definition of an "active" angler: someone who logged a catch, saved
# a spot or posted a bite report (S2F-092). Admin win-back metrics
# (AdminMetrics) and the welcome-back card (WelcomeBack) read it, and the
# win-back email (WinbackAudience) follows it, so they all agree on who is
# active.
#
# An activity event is a row in `catches` (when it was logged: `created_at`,
# never the back-datable `caught_at`), in `user_spots` (when the angler saved
# the spot, created or saved from the feed; a later soft delete of the spot
# does not undo the save) or in `spot_reports` (when the bite report was
# posted; a report hidden for review still counts). Only real anglers count:
# smoke-test accounts and official/house accounts (the founder included) are
# left out.
#
# Both methods return SQL relations, never loaded rows, so callers can
# aggregate over them in the database:
#
#   AnglerActivity.events                  # user_id, created_at (one row per event)
#   AnglerActivity.last_active_at_by_user  # user_id, last_active_at (one row per angler)
#
# `last_active_at(user)` is the single-user form (a Time or nil, one query) the
# welcome-back card (WelcomeBack) reads. Unlike the two relations it is not
# limited to the win-back population: official accounts get a value too, and
# smoke-test accounts are left for the caller to exclude.
#
# The events subquery is aliased as `user_spots` and read through UserSpot, so
# the usual query methods work on its two columns
# (`events.where(user_id: ids)`, `events.group_by_week(:created_at)`).
class AnglerActivity
  # The tables an event comes from; each has user_id and created_at.
  SOURCES = [Catch, UserSpot, SpotReport].freeze

  def self.anglers
    User.real.where(official: false)
  end

  def self.events
    arms = SOURCES.map do |model|
      model.unscoped.where(user_id: anglers.select(:id)).select(:user_id, :created_at).arel
    end
    union = arms.reduce { |all, arm| Arel::Nodes::UnionAll.new(all, arm) }
    UserSpot.unscoped.from(Arel::Nodes::TableAlias.new(union, UserSpot.table_name))
  end

  def self.last_active_at_by_user
    table = UserSpot.arel_table
    events.group(:user_id).select(table[:user_id], table[:created_at].maximum.as('last_active_at'))
  end

  def self.last_active_at(user)
    latest = SOURCES.map do |model|
      max = model.unscoped.where(user_id: user.id).select(model.arel_table[:created_at].maximum)
      Arel::Nodes::Grouping.new(max.arel)
    end
    greatest = Arel::Nodes::NamedFunction.new('GREATEST', latest)
    ActiveRecord::Base.connection.select_value(Arel::SelectManager.new.project(greatest))&.in_time_zone
  end
end

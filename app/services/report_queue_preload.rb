# frozen_string_literal: true

# Batches what the admin moderation queue needs for a page of reported items:
# each item's author, whether that author is suspended, the reporters, and the
# records the preview text reads (a catch's species, a trophy's winning catch).
# Rendered per row those are five-plus queries each; here they are a fixed
# handful for the whole queue — one query per table, whatever mix of
# Post/Spot/Catch/Comment/Trophy/SpotReport is in it.
#
# Admin::ReportsController builds one per request; ReportsHelper consults it.
class ReportQueuePreload
  def initialize(reports)
    @reports = reports
    @by_type = reports.filter_map(&:reportable).uniq.group_by { |reportable| reportable.class.name }
    attach_trophy_catches
    attach_fish
    attach_users
  end

  # The member who authored the reported record. A Spot has many owners; like
  # Reportable#content_author this names the first (lowest id).
  def author_of(reportable)
    reportable.is_a?(Spot) ? users[spot_owner_ids[reportable.id]] : reportable.user
  end

  # Same rule as User#posting_suspended?, computed once for every author.
  def suspended?(user)
    suspended_ids.include?(user.id)
  end

  private

  def of_type(type)
    @by_type.fetch(type, [])
  end

  def attach_trophy_catches
    catches = Catch.where(id: of_type('Trophy').map(&:catch_id)).index_by(&:id)
    of_type('Trophy').each { |trophy| trophy.association(:catch).target = catches[trophy.catch_id] }
  end

  # Reported catches plus the winning catches behind reported trophies.
  def catches
    @catches ||= of_type('Catch') + of_type('Trophy').filter_map(&:catch)
  end

  def attach_fish
    with_fish = catches + of_type('Trophy')
    fish = Fish.where(id: with_fish.map(&:fish_id)).index_by(&:id)
    with_fish.each { |record| record.association(:fish).target = fish[record.fish_id] }
  end

  def attach_users
    authored.each { |record| record.association(:user).target = users[record.user_id] }
  end

  # Everything with a plain `user_id`: single-author reportables (bite reports
  # included), the catches
  # behind trophies, and the reports themselves (their reporter).
  def authored
    @authored ||= of_type('Post') + of_type('Comment') + of_type('SpotReport') + catches + @reports
  end

  def users
    @users ||= User.where(id: authored.map(&:user_id) + spot_owner_ids.values).index_by(&:id)
  end

  # { spot_id => first owner's id }
  def spot_owner_ids
    @spot_owner_ids ||= UserSpot.where(spot_id: of_type('Spot').map(&:id)).group(:spot_id).minimum(:user_id)
  end

  def suspended_ids
    @suspended_ids ||= AdminMetrics.new.suspended_users.to_set { |user, _count| user.id }
  end
end

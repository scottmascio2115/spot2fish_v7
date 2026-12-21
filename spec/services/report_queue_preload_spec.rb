# frozen_string_literal: true

require 'rails_helper'

# ReportQueuePreload batches what the admin mod queue (Admin::ReportsController
# #index, read by ReportsHelper) shows per reported item. A wrong author or
# suspension flag here misleads the moderator, so these examples pin each.
RSpec.describe ReportQueuePreload do
  let(:reporter) { create(:user) }
  let(:post_author) { create(:user) }
  let(:comment_author) { create(:user) }
  let(:catch_author) { create(:user) }
  let(:trophy_author) { create(:user) }
  let(:bite_author) { create(:user) }
  let(:first_owner) { create(:user) }
  let(:second_owner) { create(:user) }

  let(:reported_post) { create(:post, user: post_author) }
  let(:reported_comment) { create(:comment, user: comment_author) }
  let(:reported_catch) { create(:catch, user: catch_author) }
  let(:reported_trophy) do
    winning = create(:catch, :public, user: trophy_author)
    create(:trophy, fish: winning.fish, catch: winning)
  end
  let(:reported_bite) { create(:spot_report, user: bite_author) }
  # Two owners; the lower id is created first, the later one is added second
  # so "first" cannot come from insertion order of user_spots alone.
  let(:reported_spot) do
    first_owner
    spot = create(:spot, users: [second_owner])
    UserSpot.create!(user: first_owner, spot: spot)
    spot
  end

  let(:reportables) do
    [reported_post, reported_comment, reported_catch, reported_trophy, reported_bite, reported_spot]
  end

  # The controller hands over `Report.pending.includes(:reportable)`; load the
  # same way so the reportables are in memory before the preload is built.
  def loaded_reports(reports)
    Report.where(id: reports.map(&:id)).includes(:reportable).order(:id).to_a
  end

  def report_all(records)
    loaded_reports(records.map { |record| create(:report, user: reporter, reportable: record) })
  end

  # A fresh record of every reportable type, each with its own author (and a
  # spot with two owners, a trophy with its own winning catch), so a larger
  # queue holds distinct records rather than more reports on the same six.
  def another_of_each_type
    spot = create(:spot, users: [create(:user)])
    UserSpot.create!(user: create(:user), spot: spot)
    winning = create(:catch, :public)
    [create(:post), create(:comment), create(:catch), create(:trophy, fish: winning.fish, catch: winning),
     create(:spot_report), spot]
  end

  # Counts the SQL a block runs, ignoring schema reflection and transaction
  # bookkeeping (savepoints of the transactional test wrapper).
  def count_queries(&)
    queries = 0
    counter = lambda do |*, payload|
      queries += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
    end
    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &)
    queries
  end

  it "author_of names each reportable's author and a spot's first owner" do
    expect(first_owner.id).to be < second_owner.id
    reports = report_all(reportables)
    orphan = create(:report, user: reporter, reportable: create(:post))
    Post.where(id: orphan.reportable_id).delete_all # leaves the report dangling

    preload = nil
    expect { preload = described_class.new(reports + loaded_reports([orphan])) }.not_to raise_error

    expect(preload.author_of(reported_post)).to eq(post_author)
    expect(preload.author_of(reported_comment)).to eq(comment_author)
    expect(preload.author_of(reported_catch)).to eq(catch_author)
    expect(preload.author_of(reported_trophy)).to eq(trophy_author)
    expect(preload.author_of(reported_bite)).to eq(bite_author)
    expect(preload.author_of(reported_spot)).to eq(first_owner)
  end

  it 'preloads authors, reporters, fish and trophy catches in a constant number of queries' do
    reports = report_all(reportables)
    trophy = reports.map(&:reportable).find { |record| record.is_a?(Trophy) }
    caught = reports.map(&:reportable).find { |record| record.is_a?(Catch) }

    preload = described_class.new(reports)
    reads = count_queries do
      reports.each do |report|
        report.user.id
        preload.author_of(report.reportable).id
      end
      [caught, trophy, trophy.catch].each { |record| record.fish.id }
      trophy.catch.user.id
    end
    expect(reads).to eq(0)

    # Twice as many reports on twelve distinct records, two of every type: the
    # build must cost the same, so a per-record lookup (one owner query per
    # spot, one catch query per trophy) shows up as a higher count.
    second_set = another_of_each_type
    doubled = loaded_reports(reports + second_set.map { |record| create(:report, reportable: record) })
    six_cost = count_queries { described_class.new(reports) }
    twelve_cost = count_queries { described_class.new(doubled) }

    expect(reports.map(&:reportable_type).uniq.size).to eq(6)
    expect(doubled.map(&:reportable).uniq.size).to eq(12)
    expect(six_cost).to eq(4)
    expect(twelve_cost).to eq(six_cost)

    # One query per table, whatever the mix: a lone report of any type runs
    # only the lookups its type needs, so it never costs more than the mix.
    another_of_each_type.each do |record|
      single = report_all([record])
      expect(count_queries { described_class.new(single) }).to be_between(1, six_cost), record.class.name
    end
  end

  it 'suspended? agrees with User#posting_suspended? at and below the threshold' do
    threshold = User::POSTING_SUSPENSION_THRESHOLD
    at_threshold = create(:user)
    below = create(:user)
    clean = create(:user)
    # Pending reports on posts and spots, the items AdminMetrics#suspended_users
    # counts (one spot among them so both pools are summed).
    create(:report, reportable: create(:spot, users: [at_threshold]))
    create_list(:post, threshold - 1, user: at_threshold).each { |p| create(:report, reportable: p) }
    create_list(:post, threshold - 1, user: below).each { |p| create(:report, reportable: p) }
    create(:post, user: clean)

    preload = described_class.new(loaded_reports(Report.all.to_a))

    [at_threshold, below, clean].each do |user|
      expect(preload.suspended?(user)).to eq(user.posting_suspended?), "disagree on #{user.id}"
    end
    expect(at_threshold.posting_suspended?).to be(true)
    expect(below.posting_suspended?).to be(false)
    expect(clean.posting_suspended?).to be(false)
  end

  it 'suspended? still agrees when reports are dismissed, repeated, on other types or on a co-owned spot' do
    threshold = User::POSTING_SUSPENSION_THRESHOLD
    # Below the threshold once only pending reports count: the last item's
    # report was dismissed, another's was reviewed.
    settled = create(:user)
    create_list(:post, threshold - 2, user: settled).each { |p| create(:report, reportable: p) }
    create(:report, reportable: create(:post, user: settled), status: :dismissed)
    create(:report, reportable: create(:post, user: settled), status: :reviewed)
    # Many pending reports on one post are one item, not many.
    piled_on = create(:user)
    pile = create(:post, user: piled_on)
    create_list(:report, threshold, reportable: pile)
    # Reports on comments and catches are not counted toward suspension.
    other_types = create(:user)
    create_list(:comment, threshold, user: other_types).each { |c| create(:report, reportable: c) }
    create_list(:catch, threshold, user: other_types).each { |c| create(:report, reportable: c) }
    # A reported spot with two owners counts for both.
    co_a = create(:user)
    co_b = create(:user)
    create_list(:post, threshold - 1, user: co_a).each { |p| create(:report, reportable: p) }
    create_list(:post, threshold - 1, user: co_b).each { |p| create(:report, reportable: p) }
    shared = create(:spot, users: [co_a])
    UserSpot.create!(user: co_b, spot: shared)
    create(:report, reportable: shared)

    preload = described_class.new(loaded_reports(Report.all.to_a))

    expected = { settled => false, piled_on => false, other_types => false, co_a => true, co_b => true }
    expected.each do |user, suspended|
      expect(user.posting_suspended?).to be(suspended), "posting_suspended? for #{user.id}"
      expect(preload.suspended?(user)).to be(suspended), "preload suspended? for #{user.id}"
    end
  end
end

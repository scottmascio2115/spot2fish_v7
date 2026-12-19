# frozen_string_literal: true

require 'rails_helper'

# The moderation queue renders one row per reported item: its author, whether
# that author is suspended, and a preview. All of it is batched per page, so
# the statement count must not grow with the length of the queue.
RSpec.describe 'Admin moderation queue: query growth', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:reporter) { create(:user) }

  before { sign_in admin }

  def report(reportable)
    create(:report, reportable: reportable, user: reporter)
  end

  # One reported item of every reportable type, each by a different author.
  def report_one_of_each
    report(create(:post))
    report(create(:spot, :public, users: create_list(:user, 2)))
    report(create(:comment))
    landed = create(:catch, :public, :with_photo, fish: create(:fish))
    report(landed)
    report(landed.trophies.first)
  end

  it 'stays flat as the queue doubles' do
    small, large = expect_flat_query_count(grow: -> { report_one_of_each }) { get admin_reports_path }

    expect(small.scan('value="Allow"').size + small.scan('>Allow<').size).to eq(5)
    expect(large.scan('value="Allow"').size + large.scan('>Allow<').size).to eq(10)
  end

  it 'bite reports in the queue add no queries per item' do
    grow = lambda do
      2.times { report(create(:spot_report, note: 'Slow on top', ice_thickness_in: 8)) }
    end
    small, large = expect_flat_query_count(grow:) { get admin_reports_path }

    expect(small.scan('Slow — Slow on top — Ice 8 in').size).to eq(2)
    expect(large.scan('Slow — Slow on top — Ice 8 in').size).to eq(4)
  end

  it 'marks exactly the authors over the suspension threshold' do
    offender = create(:user, display_name: 'Repeat Offender')
    User::POSTING_SUSPENSION_THRESHOLD.times { report(create(:post, user: offender)) }
    report(create(:spot, :public, users: [offender]))
    report(create(:post, user: create(:user, display_name: 'First Timer')))

    get admin_reports_path

    expect(offender).to be_posting_suspended
    expect(response.body.scan('m3-chip--error">Suspended').size).to eq(User::POSTING_SUSPENSION_THRESHOLD + 1)
    first_timer_row = response.body[%r{First Timer.*?</span>}m]
    expect(first_timer_row).not_to include('Suspended')
  end

  it "names a co-owned spot's first owner, as before" do
    first = create(:user, display_name: 'First Owner')
    second = create(:user, display_name: 'Second Owner')
    report(create(:spot, :public, users: [second, first]))

    get admin_reports_path

    expect(response.body).to include('First Owner')
    expect(response.body).not_to include('Second Owner')
  end
end

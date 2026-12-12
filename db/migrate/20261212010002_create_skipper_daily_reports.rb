# frozen_string_literal: true

# One row per UTC day of Skipper usage against its caps (SkipperDailyReport):
# counts only, no prompt text, no user ids, no addresses. Written by the daily
# report and by the ten-minute operations check; read by the admin AI usage
# page.
#
# New, empty table: nothing existing is touched, and the release before this
# one simply never reads it.
class CreateSkipperDailyReports < ActiveRecord::Migration[8.0]
  def change
    create_table :skipper_daily_reports do |t|
      t.date :day, null: false, index: { unique: true }
      t.integer :prompts, null: false, default: 0
      t.integer :signed_in_prompts, null: false, default: 0
      t.integer :guest_prompts, null: false, default: 0
      t.integer :members_at_cap, null: false, default: 0
      t.integer :guests_at_cap, null: false, default: 0
      t.integer :answer_errors, null: false, default: 0
      t.integer :peak_global_prompts, null: false, default: 0
      t.datetime :cap_alerted_at
      t.datetime :finalized_at
      t.timestamps
    end
  end
end

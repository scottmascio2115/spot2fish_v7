# frozen_string_literal: true

class CreateReports < ActiveRecord::Migration[8.0]
  def change
    create_table :reports do |t|
      t.references :user, null: false, foreign_key: true
      t.references :reportable, polymorphic: true, null: false
      t.text :reason
      t.integer :status, null: false, default: 0

      t.timestamps
    end

    add_index :reports, %i[user_id reportable_type reportable_id], unique: true,
                                                                   name: 'index_reports_on_user_and_reportable'
  end
end

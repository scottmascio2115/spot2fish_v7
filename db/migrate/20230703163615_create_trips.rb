class CreateTrips < ActiveRecord::Migration[6.0]
  def change
    create_table :trips do |t|
      t.string :name, null: false
      t.datetime :start_date, null: false
      t.datetime :end_date, null: false

      t.timestamps
    end

    create_table :trip_users, id: false do |t|
      t.belongs_to :trip
      t.belongs_to :user
    end

    create_table :spot_trips, id: false do |t|
      t.belongs_to :spot
      t.belongs_to :trip
    end

    add_reference :trip_emails, :trip, foreign_key: true
  end
end

class CreateThrottleLogs < ActiveRecord::Migration[7.2]
  def change
    create_table :throttle_logs do |t|
      t.string :ip
      t.string :path
      t.string :request_method
      t.datetime :timestamp

      t.timestamps
    end
  end
end

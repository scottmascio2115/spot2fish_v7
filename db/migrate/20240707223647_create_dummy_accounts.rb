class CreateDummyAccounts < ActiveRecord::Migration[7.1]
  def change
    create_table :dummy_accounts do |t|
      t.string :email
      t.boolean "email_enrolled", default: true

      t.timestamps
    end
  end
end

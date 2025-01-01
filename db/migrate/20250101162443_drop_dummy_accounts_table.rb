class DropDummyAccountsTable < ActiveRecord::Migration[8.0]
  def change
    drop_table :dummy_accounts
  end
end

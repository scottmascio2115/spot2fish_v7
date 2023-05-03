class AddColumnsToUsers < ActiveRecord::Migration[7.0]
def change
    add_column :users, :deleted_at, :datetime
    add_column :users, :agreed_to_terms, :boolean, default: false
    add_column :users, :email_enrolled, :boolean, default: true
  end
end

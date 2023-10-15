class AddColumnsToUsers < ActiveRecord::Migration[7.0]
  def change
    if Rails.env.production?
    else
      add_column :users, :agreed_to_terms, :boolean, default: false
      add_column :users, :email_enrolled, :boolean, default: true
    end
  end
end

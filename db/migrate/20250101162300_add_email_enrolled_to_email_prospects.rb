class AddEmailEnrolledToEmailProspects < ActiveRecord::Migration[8.0]
  def change
    add_column :email_prospects, :email_enrolled, :boolean, default: true, null: false
  end
end

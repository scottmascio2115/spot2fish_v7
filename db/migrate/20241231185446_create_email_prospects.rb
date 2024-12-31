class CreateEmailProspects < ActiveRecord::Migration[8.0]
  def change
    create_table :email_prospects do |t|
      t.string :email

      t.timestamps
    end
  end
end

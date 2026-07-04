# frozen_string_literal: true

class CreateRecasts < ActiveRecord::Migration[8.0]
  def change
    create_table :recasts do |t|
      t.references :user, null: false, foreign_key: true
      t.references :post, null: false, foreign_key: true

      t.timestamps
    end

    add_index :recasts, %i[user_id post_id], unique: true,
                                             name: 'index_recasts_on_user_and_post'
  end
end

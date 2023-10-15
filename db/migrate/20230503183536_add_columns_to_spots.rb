class AddColumnsToSpots < ActiveRecord::Migration[7.0]
  def change
    if Rails.env.production?
    else
      add_column :spots, :social_media, :string
      add_column :spots, :social_media_id, :decimal
      add_column :spots, :image, :string
      add_column :spots, :text, :text
      add_column :spots, :location, :string
      add_column :spots, :date, :date
      add_column :spots, :rank, :integer
      add_column :spots, :avatar, :string
      add_column :spots, :extlocation, :string
      add_column :spots, :social_media_id_str, :string
      add_column :spots, :picture, :string
      add_column :spots, :city, :string
      add_column :spots, :state, :string
      add_column :spots, :address, :string
      add_column :spots, :country, :string
      add_column :spots, :private, :boolean, default: true
      add_column :spots, :public, :boolean, default: false
      add_column :spots, :saltwater, :boolean
      add_column :spots, :freshwater, :boolean
      add_column :spots, :strategy, :text
      add_column :spots, :verified, :boolean
      add_column :spots, :deleted_at, :datetime
      add_column :spots, :picture_file_name, :string
      add_column :spots, :picture_content_type, :string
      add_column :spots, :picture_file_size, :integer
      add_column :spots, :picture_updated_at, :datetime
    end
  end
end

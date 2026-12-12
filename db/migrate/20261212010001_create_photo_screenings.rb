# frozen_string_literal: true

# One row per stored file that photo moderation (ModeratePhotoJob) has dealt
# with: the verdict when Azure Content Safety answered, or `failed` when every
# attempt was used up. A moderated photo with no row was never screened, which
# is what PhotoModerationSweep looks for.
#
# New, empty table: nothing existing is touched, and the release before this
# one simply never reads it. Rows go with their file (ON DELETE CASCADE).
class CreatePhotoScreenings < ActiveRecord::Migration[8.0]
  def change
    create_table :photo_screenings do |t|
      t.references :blob, null: false, index: { unique: true },
                          foreign_key: { to_table: :active_storage_blobs, on_delete: :cascade }
      t.string :status, null: false
      t.integer :attempts, null: false, default: 0
      t.timestamps
    end
    add_index :photo_screenings, :status, if_not_exists: true
  end
end

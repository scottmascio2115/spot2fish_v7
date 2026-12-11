# frozen_string_literal: true

# Lookup index (deliberately NOT unique — uniqueness is proposed separately,
# behind a production preflight). Used by HomeController's
# EmailProspect.find_or_create_by(email:), the model's uniqueness-validation
# SELECT, and IosAnnouncementBroadcast's prospect scope.
# Built concurrently, so it takes no write lock and cannot fail on dirty data.
class IndexEmailProspectsOnEmail < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def change
    add_index :email_prospects, :email, algorithm: :concurrently, if_not_exists: true
  end
end

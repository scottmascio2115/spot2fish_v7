# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.0].define(version: 2026_12_11_120000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "cube"
  enable_extension "earthdistance"
  enable_extension "pg_catalog.plpgsql"

  create_table "abraham_histories", id: :serial, force: :cascade do |t|
    t.string "controller_name"
    t.string "action_name"
    t.string "tour_name"
    t.integer "creator_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["created_at"], name: "index_abraham_histories_on_created_at"
    t.index ["creator_id"], name: "index_abraham_histories_on_creator_id"
    t.index ["updated_at"], name: "index_abraham_histories_on_updated_at"
  end

  create_table "action_mailbox_inbound_emails", force: :cascade do |t|
    t.integer "status", default: 0, null: false
    t.string "message_id", null: false
    t.string "message_checksum", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["message_id", "message_checksum"], name: "index_action_mailbox_inbound_emails_uniqueness", unique: true
  end

  create_table "action_text_rich_texts", force: :cascade do |t|
    t.string "name", null: false
    t.text "body"
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id", "name"], name: "index_action_text_rich_texts_uniqueness", unique: true
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "blocks", force: :cascade do |t|
    t.bigint "blocker_id", null: false
    t.bigint "blocked_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blocked_id"], name: "index_blocks_on_blocked_id"
    t.index ["blocker_id", "blocked_id"], name: "index_blocks_on_blocker_id_and_blocked_id", unique: true
    t.index ["blocker_id"], name: "index_blocks_on_blocker_id"
  end

  create_table "catches", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "spot_id"
    t.bigint "fish_id", null: false
    t.float "weight"
    t.float "length"
    t.string "bait_used"
    t.datetime "caught_at", null: false
    t.string "weather_conditions"
    t.text "notes"
    t.boolean "public", default: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "trophy_revoked_at"
    t.index ["caught_at"], name: "index_catches_on_caught_at"
    t.index ["fish_id"], name: "index_catches_on_fish_id"
    t.index ["spot_id"], name: "index_catches_on_spot_id"
    t.index ["user_id", "caught_at"], name: "index_catches_on_user_id_and_caught_at"
    t.index ["user_id"], name: "index_catches_on_user_id"
    t.index ["user_id"], name: "index_catches_on_user_id_public", where: "(public = true)"
  end

  create_table "chats", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_chats_on_user_id"
  end

  create_table "comments", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "commentable_type", null: false
    t.bigint "commentable_id", null: false
    t.index ["commentable_type", "commentable_id"], name: "index_comments_on_commentable"
    t.index ["user_id"], name: "index_comments_on_user_id"
  end

  create_table "device_tokens", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "token", null: false
    t.string "platform", default: "ios", null: false
    t.datetime "last_seen_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token"], name: "index_device_tokens_on_token", unique: true
    t.index ["user_id"], name: "index_device_tokens_on_user_id"
  end

  create_table "email_prospects", force: :cascade do |t|
    t.string "email", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "email_enrolled", default: true, null: false
    t.datetime "ios_announcement_sent_at"
    t.index ["email"], name: "index_email_prospects_on_email_unique", unique: true
  end

  create_table "fishes", force: :cascade do |t|
    t.string "name", null: false
    t.string "scientific_name"
    t.string "water_type"
    t.text "description"
    t.string "image_url"
    t.string "common_baits"
    t.string "typical_size_range"
    t.string "fishing_techniques"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_fishes_on_name", unique: true
    t.index ["scientific_name"], name: "index_fishes_on_scientific_name", unique: true, where: "(scientific_name IS NOT NULL)"
    t.index ["water_type"], name: "index_fishes_on_water_type"
  end

  create_table "follows", force: :cascade do |t|
    t.bigint "follower_id", null: false
    t.bigint "followed_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["followed_id"], name: "index_follows_on_followed_id"
    t.index ["follower_id", "followed_id"], name: "index_follows_on_follower_id_and_followed_id", unique: true
    t.index ["follower_id"], name: "index_follows_on_follower_id"
  end

  create_table "likes", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "likeable_type", null: false
    t.bigint "likeable_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["likeable_type", "likeable_id"], name: "index_likes_on_likeable"
    t.index ["user_id", "likeable_type", "likeable_id"], name: "index_likes_on_user_and_likeable", unique: true
    t.index ["user_id"], name: "index_likes_on_user_id"
  end

  create_table "messages", force: :cascade do |t|
    t.bigint "chat_id", null: false
    t.string "role", null: false
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id"], name: "index_messages_on_chat_id"
  end

  create_table "posts", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.text "body"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "link_url"
    t.string "link_provider"
    t.string "link_title"
    t.text "link_description"
    t.string "link_image_url"
    t.string "seed_key"
    t.index ["created_at"], name: "index_posts_on_created_at"
    t.index ["link_provider"], name: "index_posts_on_link_provider"
    t.index ["seed_key"], name: "index_posts_on_seed_key", unique: true
    t.index ["user_id"], name: "index_posts_on_user_id"
  end

  create_table "recasts", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "post_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["post_id"], name: "index_recasts_on_post_id"
    t.index ["user_id", "post_id"], name: "index_recasts_on_user_and_post", unique: true
    t.index ["user_id"], name: "index_recasts_on_user_id"
  end

  create_table "reports", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "reportable_type", null: false
    t.bigint "reportable_id", null: false
    t.text "reason"
    t.integer "status", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["reportable_type", "reportable_id"], name: "index_reports_on_reportable"
    t.index ["reportable_type", "reportable_id"], name: "index_reports_pending_on_reportable", where: "(status = 0)"
    t.index ["user_id", "reportable_type", "reportable_id"], name: "index_reports_on_user_and_reportable", unique: true
    t.index ["user_id"], name: "index_reports_on_user_id"
  end

  create_table "spot_shares", force: :cascade do |t|
    t.bigint "spot_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["spot_id", "user_id"], name: "index_spot_shares_on_spot_id_and_user_id", unique: true
    t.index ["spot_id"], name: "index_spot_shares_on_spot_id"
    t.index ["user_id"], name: "index_spot_shares_on_user_id"
  end

  create_table "spot_trips", id: false, force: :cascade do |t|
    t.bigint "spot_id", null: false
    t.bigint "trip_id", null: false
    t.index ["spot_id"], name: "index_spot_trips_on_spot_id"
    t.index ["trip_id", "spot_id"], name: "index_spot_trips_on_trip_id_and_spot_id", unique: true
    t.index ["trip_id"], name: "index_spot_trips_on_trip_id"
  end

  create_table "spots", force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "lat", null: false
    t.decimal "long", null: false
    t.string "social_media"
    t.decimal "social_media_id"
    t.string "image"
    t.text "text"
    t.string "location"
    t.date "date"
    t.integer "rank"
    t.string "avatar"
    t.string "extlocation"
    t.string "social_media_id_str"
    t.string "picture"
    t.string "city"
    t.string "state"
    t.string "address"
    t.string "country"
    t.boolean "saltwater"
    t.boolean "freshwater"
    t.text "strategy"
    t.boolean "verified"
    t.datetime "deleted_at"
    t.string "picture_file_name"
    t.string "picture_content_type"
    t.integer "picture_file_size"
    t.datetime "picture_updated_at"
    t.integer "visibility", default: 0, null: false
    t.string "seed_key"
    t.string "slug"
    t.index "ll_to_earth((lat)::double precision, (long)::double precision)", name: "index_spots_on_ll_to_earth_lat_long", using: :gist
    t.index ["created_at"], name: "index_spots_on_created_at"
    t.index ["lat"], name: "index_spots_on_lat"
    t.index ["long"], name: "index_spots_on_long"
    t.index ["seed_key"], name: "index_spots_on_seed_key", unique: true
    t.index ["slug"], name: "index_spots_on_slug", unique: true
    t.index ["state", "city"], name: "index_spots_on_state_and_city"
    t.index ["visibility"], name: "index_spots_on_visibility"
  end

  create_table "throttle_logs", force: :cascade do |t|
    t.string "ip"
    t.string "path"
    t.string "request_method"
    t.datetime "timestamp"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.index ["ip", "path", "timestamp"], name: "index_throttle_logs_on_ip_and_path_and_timestamp"
    t.index ["timestamp"], name: "index_throttle_logs_on_timestamp"
    t.index ["user_id", "timestamp"], name: "index_throttle_logs_on_user_id_and_timestamp"
  end

  create_table "trip_emails", force: :cascade do |t|
    t.string "email", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "trip_id"
    t.index ["email"], name: "index_trip_emails_on_email"
    t.index ["trip_id"], name: "index_trip_emails_on_trip_id"
  end

  create_table "trip_users", id: false, force: :cascade do |t|
    t.bigint "trip_id", null: false
    t.bigint "user_id", null: false
    t.index ["trip_id", "user_id"], name: "index_trip_users_on_trip_id_and_user_id", unique: true
    t.index ["trip_id"], name: "index_trip_users_on_trip_id"
    t.index ["user_id"], name: "index_trip_users_on_user_id"
  end

  create_table "trips", force: :cascade do |t|
    t.string "name", null: false
    t.datetime "start_date", precision: nil, null: false
    t.datetime "end_date", precision: nil, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "creator_id"
    t.index ["creator_id"], name: "index_trips_on_creator_id"
  end

  create_table "trophies", force: :cascade do |t|
    t.bigint "fish_id", null: false
    t.bigint "catch_id", null: false
    t.integer "category", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["catch_id"], name: "index_trophies_on_catch_id"
    t.index ["fish_id", "category"], name: "index_trophies_on_fish_id_and_category", unique: true
    t.index ["fish_id"], name: "index_trophies_on_fish_id"
  end

  create_table "user_spots", force: :cascade do |t|
    t.bigint "spot_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["spot_id"], name: "index_user_spots_on_spot_id"
    t.index ["user_id", "spot_id"], name: "index_user_spots_on_user_id_and_spot_id", unique: true
    t.index ["user_id"], name: "index_user_spots_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.boolean "admin", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "sign_in_count", default: 0, null: false
    t.datetime "current_sign_in_at"
    t.datetime "last_sign_in_at"
    t.string "current_sign_in_ip"
    t.string "last_sign_in_ip"
    t.boolean "agreed_to_terms", default: false
    t.boolean "email_enrolled", default: true
    t.string "display_name"
    t.text "bio"
    t.date "birthdate"
    t.boolean "official", default: false, null: false
    t.string "experience_level"
    t.string "favorite_species"
    t.string "home_water"
    t.string "fishing_styles", default: [], null: false, array: true
    t.string "confirmation_token"
    t.datetime "confirmed_at"
    t.datetime "confirmation_sent_at"
    t.string "unconfirmed_email"
    t.boolean "founder", default: false, null: false
    t.boolean "smoke_test", default: false, null: false
    t.datetime "feature_announcement_sent_at"
    t.datetime "ios_announcement_sent_at"
    t.index ["confirmation_token"], name: "index_users_on_confirmation_token", unique: true
    t.index ["created_at"], name: "index_users_on_created_at"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["founder"], name: "index_users_on_founder"
    t.index ["official"], name: "index_users_on_official"
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["smoke_test"], name: "index_users_on_smoke_test"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "blocks", "users", column: "blocked_id"
  add_foreign_key "blocks", "users", column: "blocker_id"
  add_foreign_key "catches", "fishes"
  add_foreign_key "catches", "spots", on_delete: :nullify
  add_foreign_key "catches", "users"
  add_foreign_key "chats", "users"
  add_foreign_key "comments", "users"
  add_foreign_key "device_tokens", "users"
  add_foreign_key "follows", "users", column: "followed_id"
  add_foreign_key "follows", "users", column: "follower_id"
  add_foreign_key "likes", "users"
  add_foreign_key "messages", "chats"
  add_foreign_key "posts", "users"
  add_foreign_key "recasts", "posts"
  add_foreign_key "recasts", "users"
  add_foreign_key "reports", "users"
  add_foreign_key "spot_shares", "spots"
  add_foreign_key "spot_shares", "users"
  add_foreign_key "spot_trips", "spots", on_delete: :cascade
  add_foreign_key "spot_trips", "trips", on_delete: :cascade
  add_foreign_key "trip_emails", "trips"
  add_foreign_key "trip_users", "trips", on_delete: :cascade
  add_foreign_key "trip_users", "users", on_delete: :cascade
  add_foreign_key "trips", "users", column: "creator_id", on_delete: :nullify
  add_foreign_key "trophies", "catches"
  add_foreign_key "trophies", "fishes"
  add_foreign_key "user_spots", "spots"
  add_foreign_key "user_spots", "users"
end

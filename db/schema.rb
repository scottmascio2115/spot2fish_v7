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

ActiveRecord::Schema[8.1].define(version: 2026_12_31_100000) do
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

  create_table "blog_page_views", force: :cascade do |t|
    t.string "page", limit: 100, null: false
    t.date "viewed_on", null: false
    t.string "visitor_digest", limit: 64, null: false
    t.datetime "created_at", null: false
    t.index ["page", "viewed_on", "visitor_digest"], name: "index_blog_page_views_once_a_day", unique: true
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
    t.string "logged_via"
    t.uuid "client_uuid"
    t.boolean "sent_late", default: false, null: false
    t.string "caught_at_zone"
    t.index ["caught_at"], name: "index_catches_on_caught_at"
    t.index ["fish_id"], name: "index_catches_on_fish_id"
    t.index ["spot_id"], name: "index_catches_on_spot_id"
    t.index ["user_id", "caught_at"], name: "index_catches_on_user_id_and_caught_at"
    t.index ["user_id", "client_uuid"], name: "index_catches_on_user_id_and_client_uuid", unique: true
    t.index ["user_id", "created_at"], name: "index_catches_on_user_id_and_created_at"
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

  create_table "deleted_catch_uuids", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.uuid "client_uuid", null: false
    t.datetime "deleted_at", null: false
    t.index ["user_id", "client_uuid"], name: "index_deleted_catch_uuids_on_user_id_and_client_uuid", unique: true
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

  create_table "photo_screenings", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "status", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blob_id"], name: "index_photo_screenings_on_blob_id", unique: true
    t.index ["status"], name: "index_photo_screenings_on_status"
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

  create_table "skipper_daily_reports", force: :cascade do |t|
    t.date "day", null: false
    t.integer "prompts", default: 0, null: false
    t.integer "signed_in_prompts", default: 0, null: false
    t.integer "guest_prompts", default: 0, null: false
    t.integer "members_at_cap", default: 0, null: false
    t.integer "guests_at_cap", default: 0, null: false
    t.integer "answer_errors", default: 0, null: false
    t.integer "peak_global_prompts", default: 0, null: false
    t.datetime "cap_alerted_at"
    t.datetime "finalized_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["day"], name: "index_skipper_daily_reports_on_day", unique: true
  end

  create_table "solid_queue_batch_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "batch_id", null: false
    t.datetime "created_at", null: false
    t.index ["batch_id"], name: "index_solid_queue_batch_executions_on_batch_id"
    t.index ["job_id"], name: "index_solid_queue_batch_executions_on_job_id", unique: true
  end

  create_table "solid_queue_batches", force: :cascade do |t|
    t.string "active_job_batch_id"
    t.string "description"
    t.text "on_finish"
    t.text "on_success"
    t.text "on_failure"
    t.text "metadata"
    t.integer "total_jobs", default: 0, null: false
    t.integer "completed_jobs", default: 0, null: false
    t.integer "failed_jobs", default: 0, null: false
    t.datetime "enqueued_at"
    t.datetime "finished_at"
    t.datetime "failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active_job_batch_id"], name: "index_solid_queue_batches_on_active_job_batch_id", unique: true
    t.index ["finished_at"], name: "index_solid_queue_batches_on_finished_at"
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.string "concurrency_key", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "queue_name", null: false
    t.string "class_name", null: false
    t.text "arguments"
    t.integer "priority", default: 0, null: false
    t.string "active_job_id"
    t.datetime "scheduled_at"
    t.datetime "finished_at"
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "batch_id"
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["batch_id"], name: "index_solid_queue_jobs_on_batch_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.string "queue_name", null: false
    t.datetime "created_at", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.bigint "supervisor_id"
    t.integer "pid", null: false
    t.string "hostname"
    t.text "metadata"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "task_key", null: false
    t.datetime "run_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.string "key", null: false
    t.string "schedule", null: false
    t.string "command", limit: 2048
    t.string "class_name"
    t.text "arguments"
    t.string "queue_name"
    t.integer "priority", default: 0
    t.boolean "static", default: true, null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "scheduled_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.string "key", null: false
    t.integer "value", default: 1, null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "spot_reports", force: :cascade do |t|
    t.bigint "spot_id", null: false
    t.bigint "user_id", null: false
    t.integer "bite", null: false
    t.string "note", limit: 140
    t.decimal "ice_thickness_in", precision: 4, scale: 1
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["spot_id", "created_at"], name: "index_spot_reports_on_spot_id_and_created_at"
    t.index ["user_id", "created_at"], name: "index_spot_reports_on_user_id_and_created_at"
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
    t.boolean "want_to_try", default: false, null: false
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
    t.datetime "light_times_seen_at"
    t.index ["spot_id"], name: "index_user_spots_on_spot_id"
    t.index ["user_id", "created_at"], name: "index_user_spots_on_user_id_and_created_at"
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
    t.integer "failed_attempts", default: 0, null: false
    t.datetime "locked_at"
    t.string "email_opt_outs", default: [], null: false, array: true
    t.datetime "winback_email_sent_at"
    t.datetime "welcome_back_seen_at"
    t.datetime "trophy_beaten_notified_at"
    t.datetime "spot_patterns_seen_at"
    t.datetime "trip_forecast_seen_at"
    t.string "signup_source", limit: 30
    t.datetime "share_recheck_done_at"
    t.datetime "season_review_seen_at"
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
  add_foreign_key "deleted_catch_uuids", "users", on_delete: :cascade
  add_foreign_key "device_tokens", "users"
  add_foreign_key "follows", "users", column: "followed_id"
  add_foreign_key "follows", "users", column: "follower_id"
  add_foreign_key "likes", "users"
  add_foreign_key "messages", "chats"
  add_foreign_key "photo_screenings", "active_storage_blobs", column: "blob_id", on_delete: :cascade
  add_foreign_key "posts", "users"
  add_foreign_key "recasts", "posts"
  add_foreign_key "recasts", "users"
  add_foreign_key "reports", "users"
  add_foreign_key "solid_queue_batch_executions", "solid_queue_batches", column: "batch_id", on_delete: :cascade
  add_foreign_key "solid_queue_batch_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "spot_reports", "spots", on_delete: :cascade
  add_foreign_key "spot_reports", "users", on_delete: :cascade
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

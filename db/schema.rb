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

ActiveRecord::Schema[8.1].define(version: 2026_12_25_180000) do
  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "blog_comments", force: :cascade do |t|
    t.integer "blog_post_id", null: false
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["blog_post_id", "created_at"], name: "index_blog_comments_on_blog_post_id_and_created_at"
    t.index ["blog_post_id"], name: "index_blog_comments_on_blog_post_id"
    t.index ["user_id"], name: "index_blog_comments_on_user_id"
  end

  create_table "blog_posts", force: :cascade do |t|
    t.integer "challenge_id", null: false
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.boolean "visible", default: true, null: false
    t.index ["challenge_id", "created_at"], name: "index_blog_posts_on_challenge_id_and_created_at"
    t.index ["challenge_id"], name: "index_blog_posts_on_challenge_id"
    t.index ["user_id"], name: "index_blog_posts_on_user_id"
    t.index ["visible"], name: "index_blog_posts_on_visible"
  end

  create_table "campus_connections", force: :cascade do |t|
    t.datetime "approved_at"
    t.string "callback_url"
    t.string "campus_name", null: false
    t.integer "challenge_id"
    t.datetime "created_at", null: false
    t.string "hub_url", null: false
    t.string "sso_secret", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["challenge_id"], name: "index_campus_connections_on_challenge_id"
    t.index ["hub_url"], name: "index_campus_connections_on_hub_url", unique: true
    t.index ["user_id"], name: "index_campus_connections_on_user_id"
  end

  create_table "challenges", force: :cascade do |t|
    t.string "api_key"
    t.boolean "auto_remove_inactive_from_groups", default: false, null: false
    t.integer "chapters_per_day", default: 1, null: false
    t.datetime "created_at", null: false
    t.integer "creator_id", null: false
    t.text "description"
    t.date "end_date"
    t.boolean "freeze_comeback_grace", default: true, null: false
    t.integer "freeze_milestone_interval", default: 7, null: false
    t.text "freeze_reward_weeks", default: "[]"
    t.boolean "hidden", default: false, null: false
    t.boolean "hide_copyright", default: false, null: false
    t.integer "initial_streak_freezes", default: 1, null: false
    t.string "invitation_token"
    t.boolean "locked", default: false, null: false
    t.integer "max_streak_freezes", default: 2, null: false
    t.text "message_of_the_day"
    t.string "name"
    t.text "skip_dates", default: "[]"
    t.text "skip_days_of_week", default: "[]"
    t.date "start_date"
    t.date "stats_end_date"
    t.date "stats_start_date"
    t.boolean "streak_freezes_enabled", default: false, null: false
    t.string "timezone"
    t.datetime "updated_at", null: false
    t.boolean "verse_comments_enabled", default: true, null: false
    t.index ["api_key"], name: "index_challenges_on_api_key", unique: true
    t.index ["creator_id"], name: "index_challenges_on_creator_id"
    t.index ["invitation_token"], name: "index_challenges_on_invitation_token", unique: true
  end

  create_table "email_login_tokens", force: :cascade do |t|
    t.integer "challenge_id", null: false
    t.datetime "clicked_at"
    t.datetime "created_at", null: false
    t.integer "reading_id", null: false
    t.datetime "sent_at"
    t.integer "session_version", default: 0, null: false
    t.string "token", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["challenge_id"], name: "index_email_login_tokens_on_challenge_id"
    t.index ["reading_id"], name: "index_email_login_tokens_on_reading_id"
    t.index ["token"], name: "index_email_login_tokens_on_token", unique: true
    t.index ["user_id"], name: "index_email_login_tokens_on_user_id"
  end

  create_table "export", id: false, force: :cascade do |t|
    t.integer "book_number"
    t.integer "chapter_number"
    t.integer "verse_number"
    t.text "verse_text"
  end

  create_table "feedbacks", force: :cascade do |t|
    t.integer "category"
    t.datetime "created_at", null: false
    t.text "message"
    t.string "subject"
    t.datetime "updated_at", null: false
    t.integer "user_id"
    t.index ["user_id"], name: "index_feedbacks_on_user_id"
  end

  create_table "group_messages", force: :cascade do |t|
    t.text "content"
    t.datetime "created_at", null: false
    t.integer "group_id", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["group_id"], name: "index_group_messages_on_group_id"
    t.index ["user_id"], name: "index_group_messages_on_user_id"
  end

  create_table "groups", force: :cascade do |t|
    t.integer "challenge_id", null: false
    t.boolean "closed_to_new_members", default: false, null: false
    t.string "country_code", limit: 2
    t.datetime "created_at", null: false
    t.integer "creator_id", null: false
    t.text "motto"
    t.string "name"
    t.string "token"
    t.datetime "updated_at", null: false
    t.index ["challenge_id"], name: "index_groups_on_challenge_id"
    t.index ["creator_id"], name: "index_groups_on_creator_id"
    t.index ["token"], name: "index_groups_on_token", unique: true
  end

  create_table "notification_deliveries", force: :cascade do |t|
    t.integer "attempts", default: 0, null: false
    t.datetime "available_at", null: false
    t.integer "challenge_id"
    t.string "channel", null: false
    t.datetime "created_at", null: false
    t.string "deduplication_key", null: false
    t.datetime "delivered_at"
    t.datetime "expires_at", null: false
    t.string "kind", null: false
    t.string "last_error"
    t.datetime "locked_at"
    t.json "payload", default: {}, null: false
    t.integer "push_subscription_id"
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["challenge_id"], name: "index_notification_deliveries_on_challenge_id"
    t.index ["deduplication_key"], name: "index_notification_deliveries_on_deduplication_key", unique: true
    t.index ["push_subscription_id"], name: "index_notification_deliveries_on_push_subscription_id"
    t.index ["status", "available_at"], name: "index_notification_deliveries_on_status_and_available_at"
    t.index ["user_id"], name: "index_notification_deliveries_on_user_id"
  end

  create_table "pokes", force: :cascade do |t|
    t.integer "challenge_id", null: false
    t.datetime "created_at", null: false
    t.date "poked_on", null: false
    t.integer "pokee_id", null: false
    t.integer "poker_id", null: false
    t.datetime "updated_at", null: false
    t.index ["challenge_id"], name: "index_pokes_on_challenge_id"
    t.index ["pokee_id"], name: "index_pokes_on_pokee_id"
    t.index ["poker_id", "pokee_id", "challenge_id", "poked_on"], name: "index_pokes_uniqueness", unique: true
  end

  create_table "push_subscriptions", force: :cascade do |t|
    t.string "auth_key", null: false
    t.datetime "created_at", null: false
    t.string "device_token"
    t.string "endpoint", null: false
    t.string "p256dh_key", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["device_token"], name: "index_push_subscriptions_on_device_token", unique: true
    t.index ["endpoint"], name: "index_push_subscriptions_on_endpoint", unique: true
    t.index ["user_id"], name: "index_push_subscriptions_on_user_id"
  end

  create_table "reading_presences", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "last_heartbeat_at", null: false
    t.integer "reading_id", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["reading_id", "last_heartbeat_at"], name: "index_reading_presences_on_reading_id_and_last_heartbeat_at"
    t.index ["reading_id"], name: "index_reading_presences_on_reading_id"
    t.index ["user_id", "reading_id"], name: "index_reading_presences_on_user_id_and_reading_id", unique: true
    t.index ["user_id"], name: "index_reading_presences_on_user_id"
  end

  create_table "readings", force: :cascade do |t|
    t.integer "book_number"
    t.integer "challenge_id", null: false
    t.integer "chapter_number"
    t.datetime "created_at", null: false
    t.datetime "presence_broadcast_at"
    t.string "presence_digest"
    t.date "scheduled_date"
    t.datetime "updated_at", null: false
    t.index ["challenge_id"], name: "index_readings_on_challenge_id"
  end

  create_table "seven_day_lobbies", force: :cascade do |t|
    t.integer "challenge_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["challenge_id", "user_id"], name: "index_seven_day_lobbies_on_challenge_id_and_user_id", unique: true
    t.index ["challenge_id"], name: "index_seven_day_lobbies_on_challenge_id"
    t.index ["user_id"], name: "index_seven_day_lobbies_on_user_id"
  end

  create_table "solid_cable_messages", force: :cascade do |t|
    t.binary "channel", limit: 1024, null: false
    t.integer "channel_hash", limit: 8, null: false
    t.datetime "created_at", null: false
    t.binary "payload", limit: 536870912, null: false
    t.index ["channel"], name: "index_solid_cable_messages_on_channel"
    t.index ["channel_hash"], name: "index_solid_cable_messages_on_channel_hash"
    t.index ["created_at"], name: "index_solid_cable_messages_on_created_at"
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.string "concurrency_key", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "error"
    t.bigint "job_id", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "active_job_id"
    t.text "arguments"
    t.string "class_name", null: false
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "finished_at"
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at"
    t.datetime "updated_at", null: false
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "queue_name", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "hostname"
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.text "metadata"
    t.string "name", null: false
    t.integer "pid", null: false
    t.bigint "supervisor_id"
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.datetime "run_at", null: false
    t.string "task_key", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.text "arguments"
    t.string "class_name"
    t.string "command", limit: 2048
    t.datetime "created_at", null: false
    t.text "description"
    t.string "key", null: false
    t.integer "priority", default: 0
    t.string "queue_name"
    t.string "schedule", null: false
    t.boolean "static", default: true, null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "key", null: false
    t.datetime "updated_at", null: false
    t.integer "value", default: 1, null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "sprint_winners", force: :cascade do |t|
    t.integer "completion_percentage", null: false
    t.datetime "created_at", null: false
    t.integer "group_id"
    t.string "group_name"
    t.integer "on_schedule_percentage", null: false
    t.integer "sprint_id", null: false
    t.datetime "updated_at", null: false
    t.index ["group_id"], name: "index_sprint_winners_on_group_id"
    t.index ["sprint_id", "group_id"], name: "index_sprint_winners_on_sprint_id_and_group_id", unique: true
    t.index ["sprint_id"], name: "index_sprint_winners_on_sprint_id"
  end

  create_table "sprints", force: :cascade do |t|
    t.date "begin_date"
    t.integer "challenge_id", null: false
    t.datetime "created_at", null: false
    t.date "end_date"
    t.string "title"
    t.datetime "updated_at", null: false
    t.index ["challenge_id"], name: "index_sprints_on_challenge_id"
  end

  create_table "sso_identities", force: :cascade do |t|
    t.integer "campus_connection_id", null: false
    t.datetime "created_at", null: false
    t.string "subject", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["campus_connection_id", "subject"], name: "index_sso_identities_on_campus_connection_id_and_subject", unique: true
    t.index ["campus_connection_id"], name: "index_sso_identities_on_campus_connection_id"
    t.index ["user_id"], name: "index_sso_identities_on_user_id"
  end

  create_table "streak_freezes", force: :cascade do |t|
    t.integer "challenge_id", null: false
    t.datetime "created_at", null: false
    t.string "reason", default: "auto", null: false
    t.datetime "updated_at", null: false
    t.date "used_on_date", null: false
    t.integer "user_id", null: false
    t.index ["challenge_id", "used_on_date"], name: "index_streak_freezes_on_challenge_id_and_used_on_date"
    t.index ["user_id", "challenge_id", "used_on_date"], name: "index_streak_freezes_uniqueness", unique: true
  end

  create_table "user_badges", force: :cascade do |t|
    t.string "badge_key", null: false
    t.integer "challenge_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["badge_key"], name: "index_user_badges_on_badge_key"
    t.index ["challenge_id"], name: "index_user_badges_on_challenge_id"
    t.index ["user_id", "badge_key", "challenge_id"], name: "index_user_badges_on_user_id_and_badge_key_and_challenge_id", unique: true
    t.index ["user_id"], name: "index_user_badges_on_user_id"
  end

  create_table "user_challenge_enrollments", force: :cascade do |t|
    t.text "awarded_freeze_milestones", default: "[]"
    t.text "awarded_freeze_weeks", default: "[]"
    t.integer "challenge_id", null: false
    t.datetime "created_at", null: false
    t.string "last_comeback_grace_week"
    t.string "role", default: "member", null: false
    t.integer "streak_freezes_count", default: 1, null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["challenge_id"], name: "index_user_challenge_enrollments_on_challenge_id"
    t.index ["user_id", "challenge_id"], name: "index_user_challenge_enrollments_on_user_and_challenge", unique: true
    t.index ["user_id"], name: "index_user_challenge_enrollments_on_user_id"
  end

  create_table "user_group_enrollments", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "group_id", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["group_id"], name: "index_user_group_enrollments_on_group_id"
    t.index ["user_id", "group_id"], name: "index_user_group_enrollments_on_user_id_and_group_id", unique: true
    t.index ["user_id"], name: "index_user_group_enrollments_on_user_id"
  end

  create_table "user_readings", force: :cascade do |t|
    t.integer "active_readers_at_completion", default: 0, null: false
    t.date "completed_on"
    t.datetime "created_at", null: false
    t.datetime "effects_processed_at"
    t.integer "reading_id", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["effects_processed_at"], name: "index_user_readings_on_effects_processed_at"
    t.index ["reading_id"], name: "index_user_readings_on_reading_id"
    t.index ["user_id", "reading_id"], name: "index_user_readings_on_user_id_and_reading_id", unique: true
    t.index ["user_id"], name: "index_user_readings_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.boolean "admin", default: false, null: false
    t.boolean "can_create_challenges", default: false, null: false
    t.datetime "created_at", null: false
    t.boolean "daily_email", default: true
    t.integer "daily_email_hour", default: 6, null: false
    t.string "email"
    t.string "equipped_badge_key"
    t.integer "evening_reminder_hour", default: 20, null: false
    t.boolean "group_reminder_email", default: false, null: false
    t.boolean "group_reminder_push", default: true, null: false
    t.date "last_group_reminder_sent_on"
    t.date "last_streak_reminder_sent_on"
    t.string "password_digest"
    t.datetime "password_reset_sent_at"
    t.string "reset_digest"
    t.integer "session_version", default: 0, null: false
    t.boolean "smart_reminder_enabled", default: true, null: false
    t.boolean "streak_reminder_email", default: false, null: false
    t.boolean "streak_reminder_push", default: true, null: false
    t.string "timezone"
    t.string "unsubscribe_digest"
    t.datetime "unsubscribe_sent_at"
    t.datetime "updated_at", null: false
    t.string "username"
    t.string "version", default: "ESV"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["username"], name: "index_users_on_username", unique: true
  end

  create_table "verse_likes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "reading_id", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.integer "verse_number", null: false
    t.index ["reading_id"], name: "index_verse_likes_on_reading_id"
    t.index ["user_id", "reading_id", "verse_number"], name: "index_verse_likes_on_user_id_and_reading_id_and_verse_number", unique: true
    t.index ["user_id"], name: "index_verse_likes_on_user_id"
  end

  create_table "verse_messages", force: :cascade do |t|
    t.text "content"
    t.datetime "created_at", null: false
    t.integer "reading_id", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.integer "verse_number", null: false
    t.index ["created_at"], name: "index_verse_messages_on_created_at"
    t.index ["reading_id", "verse_number"], name: "index_verse_messages_on_reading_id_and_verse_number"
    t.index ["reading_id"], name: "index_verse_messages_on_reading_id"
    t.index ["user_id"], name: "index_verse_messages_on_user_id"
  end

  create_table "verses", force: :cascade do |t|
    t.integer "book_number"
    t.integer "chapter_number"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "verse_number"
    t.text "verse_text"
    t.string "version"
    t.index ["book_number"], name: "index_verses_on_book_number"
    t.index ["chapter_number"], name: "index_verses_on_chapter_number"
    t.index ["verse_number"], name: "index_verses_on_verse_number"
    t.index ["version", "book_number", "chapter_number", "verse_number"], name: "index_verses_on_version_book_chapter_verse", unique: true
    t.index ["version"], name: "index_verses_on_version"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "blog_comments", "blog_posts"
  add_foreign_key "blog_comments", "users"
  add_foreign_key "blog_posts", "challenges"
  add_foreign_key "blog_posts", "users"
  add_foreign_key "campus_connections", "challenges"
  add_foreign_key "campus_connections", "users"
  add_foreign_key "challenges", "users", column: "creator_id"
  add_foreign_key "email_login_tokens", "challenges"
  add_foreign_key "email_login_tokens", "readings"
  add_foreign_key "email_login_tokens", "users"
  add_foreign_key "feedbacks", "users"
  add_foreign_key "group_messages", "groups"
  add_foreign_key "group_messages", "users"
  add_foreign_key "groups", "challenges"
  add_foreign_key "groups", "users", column: "creator_id"
  add_foreign_key "notification_deliveries", "challenges"
  add_foreign_key "notification_deliveries", "push_subscriptions", on_delete: :nullify
  add_foreign_key "notification_deliveries", "users"
  add_foreign_key "push_subscriptions", "users"
  add_foreign_key "reading_presences", "readings"
  add_foreign_key "reading_presences", "users"
  add_foreign_key "readings", "challenges"
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "sprint_winners", "groups"
  add_foreign_key "sprint_winners", "sprints"
  add_foreign_key "sprints", "challenges"
  add_foreign_key "sso_identities", "campus_connections"
  add_foreign_key "sso_identities", "users"
  add_foreign_key "streak_freezes", "challenges"
  add_foreign_key "streak_freezes", "users"
  add_foreign_key "user_badges", "challenges"
  add_foreign_key "user_badges", "users"
  add_foreign_key "user_challenge_enrollments", "challenges"
  add_foreign_key "user_challenge_enrollments", "users"
  add_foreign_key "user_group_enrollments", "groups"
  add_foreign_key "user_group_enrollments", "users"
  add_foreign_key "user_readings", "readings"
  add_foreign_key "user_readings", "users"
  add_foreign_key "verse_likes", "readings"
  add_foreign_key "verse_likes", "users"
  add_foreign_key "verse_messages", "readings"
  add_foreign_key "verse_messages", "users"
end

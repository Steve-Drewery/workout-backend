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

ActiveRecord::Schema[8.1].define(version: 2025_12_13_000007) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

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

  create_table "connection_requests", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "message"
    t.bigint "receiver_id", null: false
    t.bigint "requester_id", null: false
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_connection_requests_on_created_at"
    t.index ["receiver_id"], name: "index_connection_requests_on_receiver_id"
    t.index ["requester_id", "receiver_id"], name: "index_connection_requests_on_requester_id_and_receiver_id", unique: true
    t.index ["requester_id"], name: "index_connection_requests_on_requester_id"
    t.index ["status"], name: "index_connection_requests_on_status"
  end

  create_table "connections", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "coach_id", null: false
    t.datetime "connected_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id"], name: "index_connections_on_client_id"
    t.index ["coach_id", "client_id"], name: "index_connections_on_coach_id_and_client_id", unique: true
    t.index ["coach_id"], name: "index_connections_on_coach_id"
  end

  create_table "conversations", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "coach_id", null: false
    t.datetime "created_at", null: false
    t.datetime "last_message_at"
    t.datetime "updated_at", null: false
    t.index ["client_id"], name: "index_conversations_on_client_id"
    t.index ["coach_id", "client_id"], name: "index_conversations_on_coach_id_and_client_id", unique: true
    t.index ["coach_id"], name: "index_conversations_on_coach_id"
    t.index ["last_message_at"], name: "index_conversations_on_last_message_at"
  end

  create_table "exercise_logs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "exercise_id", null: false
    t.integer "reps_completed", null: false
    t.integer "rpe_used"
    t.integer "set_number", null: false
    t.datetime "updated_at", null: false
    t.decimal "weight_used", precision: 8, scale: 2
    t.bigint "workout_session_id", null: false
    t.index ["exercise_id"], name: "index_exercise_logs_on_exercise_id"
    t.index ["workout_session_id", "exercise_id", "set_number"], name: "index_exercise_logs_on_session_exercise_set"
    t.index ["workout_session_id"], name: "index_exercise_logs_on_workout_session_id"
  end

  create_table "exercises", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.text "notes"
    t.integer "order_position", null: false
    t.integer "reps", null: false
    t.integer "reps_max"
    t.integer "reps_min"
    t.integer "rpe"
    t.integer "sets", null: false
    t.integer "sets_max"
    t.integer "sets_min"
    t.decimal "target_weight", precision: 8, scale: 2
    t.decimal "target_weight_min", precision: 8, scale: 2
    t.datetime "updated_at", null: false
    t.string "weight_unit", default: "kg", null: false
    t.bigint "workout_day_id", null: false
    t.index ["name"], name: "index_exercises_on_name"
    t.index ["workout_day_id", "order_position"], name: "index_exercises_on_workout_day_id_and_order_position"
    t.index ["workout_day_id"], name: "index_exercises_on_workout_day_id"
  end

  create_table "messages", force: :cascade do |t|
    t.text "content", null: false
    t.bigint "conversation_id", null: false
    t.datetime "created_at", null: false
    t.boolean "read", default: false, null: false
    t.bigint "sender_id", null: false
    t.datetime "updated_at", null: false
    t.index ["conversation_id"], name: "index_messages_on_conversation_id"
    t.index ["created_at"], name: "index_messages_on_created_at"
    t.index ["read"], name: "index_messages_on_read"
    t.index ["sender_id"], name: "index_messages_on_sender_id"
  end

  create_table "notifications", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "message"
    t.jsonb "metadata"
    t.boolean "read", default: false, null: false
    t.string "title", null: false
    t.string "type", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["created_at"], name: "index_notifications_on_created_at"
    t.index ["read"], name: "index_notifications_on_read"
    t.index ["type"], name: "index_notifications_on_type"
    t.index ["user_id", "read"], name: "index_notifications_on_user_id_and_read"
    t.index ["user_id"], name: "index_notifications_on_user_id"
  end

  create_table "shared_plans", force: :cascade do |t|
    t.bigint "client_id", null: false
    t.bigint "coach_id", null: false
    t.datetime "created_at", null: false
    t.text "message"
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.bigint "workout_plan_id", null: false
    t.index ["client_id"], name: "index_shared_plans_on_client_id"
    t.index ["coach_id"], name: "index_shared_plans_on_coach_id"
    t.index ["created_at"], name: "index_shared_plans_on_created_at"
    t.index ["status"], name: "index_shared_plans_on_status"
    t.index ["workout_plan_id", "client_id"], name: "index_shared_plans_on_workout_plan_id_and_client_id", unique: true
    t.index ["workout_plan_id"], name: "index_shared_plans_on_workout_plan_id"
  end

  create_table "suggestions", force: :cascade do |t|
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["created_at"], name: "index_suggestions_on_created_at"
    t.index ["user_id"], name: "index_suggestions_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "avatar_url"
    t.datetime "created_at", null: false
    t.bigint "current_plan_id"
    t.string "email", null: false
    t.string "google_id", null: false
    t.string "name", null: false
    t.string "role", default: "user", null: false
    t.datetime "updated_at", null: false
    t.index ["current_plan_id"], name: "index_users_on_current_plan_id"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["google_id"], name: "index_users_on_google_id", unique: true
    t.index ["role"], name: "index_users_on_role"
  end

  create_table "workout_days", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "day_number", null: false
    t.datetime "updated_at", null: false
    t.integer "week_number", null: false
    t.bigint "workout_plan_id", null: false
    t.index ["workout_plan_id", "week_number", "day_number"], name: "index_workout_days_on_plan_week_day"
    t.index ["workout_plan_id"], name: "index_workout_days_on_workout_plan_id"
  end

  create_table "workout_plans", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.string "pdf_file_url"
    t.jsonb "raw_data"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["user_id"], name: "index_workout_plans_on_user_id"
  end

  create_table "workout_sessions", force: :cascade do |t|
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.integer "duration"
    t.text "notes"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.bigint "workout_day_id", null: false
    t.index ["user_id", "completed_at"], name: "index_workout_sessions_on_user_id_and_completed_at"
    t.index ["user_id", "created_at"], name: "index_sessions_user_created"
    t.index ["user_id", "workout_day_id", "completed_at"], name: "index_sessions_user_day_completed"
    t.index ["user_id"], name: "index_workout_sessions_on_user_id"
    t.index ["workout_day_id"], name: "index_workout_sessions_on_workout_day_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "connection_requests", "users", column: "receiver_id"
  add_foreign_key "connection_requests", "users", column: "requester_id"
  add_foreign_key "connections", "users", column: "client_id"
  add_foreign_key "connections", "users", column: "coach_id"
  add_foreign_key "conversations", "users", column: "client_id"
  add_foreign_key "conversations", "users", column: "coach_id"
  add_foreign_key "exercise_logs", "exercises"
  add_foreign_key "exercise_logs", "workout_sessions"
  add_foreign_key "exercises", "workout_days"
  add_foreign_key "messages", "conversations"
  add_foreign_key "messages", "users", column: "sender_id"
  add_foreign_key "notifications", "users"
  add_foreign_key "shared_plans", "users", column: "client_id"
  add_foreign_key "shared_plans", "users", column: "coach_id"
  add_foreign_key "shared_plans", "workout_plans"
  add_foreign_key "suggestions", "users"
  add_foreign_key "users", "workout_plans", column: "current_plan_id"
  add_foreign_key "workout_days", "workout_plans"
  add_foreign_key "workout_plans", "users"
  add_foreign_key "workout_sessions", "users"
  add_foreign_key "workout_sessions", "workout_days"
end

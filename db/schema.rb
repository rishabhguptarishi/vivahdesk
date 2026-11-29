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

ActiveRecord::Schema[8.1].define(version: 2026_11_30_100007) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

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

  create_table "ask_questions", force: :cascade do |t|
    t.bigint "wedding_id", null: false
    t.bigint "user_id"
    t.bigint "household_id"
    t.string "question", limit: 500, null: false
    t.text "answer"
    t.jsonb "tools_used", default: [], null: false
    t.integer "input_tokens", default: 0, null: false
    t.integer "output_tokens", default: 0, null: false
    t.string "status", default: "pending", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["household_id"], name: "index_ask_questions_on_household_id"
    t.index ["user_id"], name: "index_ask_questions_on_user_id"
    t.index ["wedding_id"], name: "index_ask_questions_on_wedding_id"
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying, 'answered'::character varying, 'failed'::character varying, 'refused'::character varying]::text[])", name: "ask_questions_status_check"
  end

  create_table "event_reminders", force: :cascade do |t|
    t.bigint "event_id", null: false
    t.bigint "household_id", null: false
    t.string "channel", null: false
    t.datetime "sent_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["event_id", "household_id", "channel"], name: "index_event_reminders_uniqueness", unique: true
    t.index ["event_id"], name: "index_event_reminders_on_event_id"
    t.index ["household_id"], name: "index_event_reminders_on_household_id"
    t.check_constraint "channel::text = ANY (ARRAY['push'::character varying::text, 'whatsapp'::character varying::text])", name: "event_reminders_channel_check"
  end

  create_table "events", force: :cascade do |t|
    t.bigint "wedding_id", null: false
    t.string "name", null: false
    t.string "kind", default: "other", null: false
    t.datetime "starts_at", null: false
    t.datetime "ends_at"
    t.string "venue_name"
    t.text "address"
    t.string "map_url"
    t.string "dress_code"
    t.text "notes"
    t.integer "position", null: false
    t.boolean "visible_to_guests", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "remind_minutes_before", default: 30, null: false
    t.index ["wedding_id", "position"], name: "index_events_on_wedding_id_and_position"
    t.index ["wedding_id"], name: "index_events_on_wedding_id"
  end

  create_table "guests", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.string "name", null: false
    t.string "age_group", default: "adult", null: false
    t.string "phone"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "relation"
    t.boolean "added_by_guest", default: false, null: false
    t.datetime "reviewed_at"
    t.boolean "main_contact", default: false, null: false
    t.index ["household_id"], name: "index_guests_on_household_id"
    t.index ["household_id"], name: "index_guests_one_main_contact_per_household", unique: true, where: "main_contact"
  end

  create_table "households", force: :cascade do |t|
    t.bigint "wedding_id", null: false
    t.string "name", null: false
    t.string "side", default: "both", null: false
    t.string "phone"
    t.text "notes"
    t.string "locale", null: false
    t.string "token", null: false
    t.datetime "link_shared_at"
    t.datetime "discarded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "response", default: "pending", null: false
    t.datetime "responded_at"
    t.text "dietary_note"
    t.boolean "whatsapp_reminders", default: true, null: false
    t.index ["token"], name: "index_households_on_token", unique: true
    t.index ["wedding_id", "discarded_at"], name: "index_households_on_wedding_id_and_discarded_at"
    t.index ["wedding_id"], name: "index_households_on_wedding_id"
  end

  create_table "login_codes", force: :cascade do |t|
    t.string "email", null: false
    t.string "code_digest", null: false
    t.string "salt", null: false
    t.datetime "expires_at", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_login_codes_on_email"
  end

  create_table "member_invites", force: :cascade do |t|
    t.bigint "wedding_id", null: false
    t.bigint "invited_by_id", null: false
    t.string "email", null: false
    t.string "role", default: "organizer", null: false
    t.string "token_digest", null: false
    t.datetime "expires_at", null: false
    t.datetime "accepted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["invited_by_id"], name: "index_member_invites_on_invited_by_id"
    t.index ["token_digest"], name: "index_member_invites_on_token_digest", unique: true
    t.index ["wedding_id"], name: "index_member_invites_on_wedding_id"
  end

  create_table "memberships", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "wedding_id", null: false
    t.string "role", default: "organizer", null: false
    t.string "label"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "wedding_id"], name: "index_memberships_on_user_id_and_wedding_id", unique: true
    t.index ["user_id"], name: "index_memberships_on_user_id"
    t.index ["wedding_id"], name: "index_memberships_on_wedding_id"
  end

  create_table "menu_items", force: :cascade do |t|
    t.bigint "event_id", null: false
    t.string "course", null: false
    t.string "name", limit: 100, null: false
    t.string "diet", null: false
    t.integer "position", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["event_id", "position"], name: "index_menu_items_on_event_id_and_position"
  end

  create_table "push_subscriptions", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.string "endpoint", limit: 2000, null: false
    t.string "p256dh", null: false
    t.string "auth", null: false
    t.string "locale", default: "en", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["endpoint"], name: "index_push_subscriptions_on_endpoint", unique: true
    t.index ["household_id"], name: "index_push_subscriptions_on_household_id"
  end

  create_table "rsvp_changes", force: :cascade do |t|
    t.bigint "wedding_id", null: false
    t.bigint "household_id", null: false
    t.string "kind", null: false
    t.string "actor_label", null: false
    t.string "old_value"
    t.string "new_value"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["household_id"], name: "index_rsvp_changes_on_household_id"
    t.index ["wedding_id"], name: "index_rsvp_changes_on_wedding_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "travel_plans", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.bigint "guest_id"
    t.date "arrival_on"
    t.time "arrival_time"
    t.date "departure_on"
    t.time "departure_time"
    t.string "transport_mode"
    t.string "transport_number"
    t.string "station"
    t.boolean "needs_parking", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["guest_id"], name: "index_travel_plans_on_guest_id", unique: true
    t.index ["household_id"], name: "index_travel_plans_on_household_id"
    t.index ["household_id"], name: "index_travel_plans_one_family_plan_per_household", unique: true, where: "(guest_id IS NULL)"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", null: false
    t.string "name"
    t.string "phone"
    t.string "locale"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
  end

  create_table "wedding_exports", force: :cascade do |t|
    t.bigint "wedding_id", null: false
    t.bigint "requested_by_id", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_wedding_exports_on_expires_at"
    t.index ["requested_by_id"], name: "index_wedding_exports_on_requested_by_id"
    t.index ["wedding_id"], name: "index_wedding_exports_on_wedding_id"
  end

  create_table "weddings", force: :cascade do |t|
    t.string "title", null: false
    t.string "slug", null: false
    t.string "time_zone", default: "Asia/Kolkata", null: false
    t.string "default_locale", default: "en", null: false
    t.date "starts_on", null: false
    t.date "ends_on", null: false
    t.date "rsvp_deadline_on"
    t.string "bride_side_label"
    t.string "groom_side_label"
    t.text "whatsapp_template"
    t.datetime "discarded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["discarded_at"], name: "index_weddings_on_discarded_at"
    t.index ["slug"], name: "index_weddings_on_slug", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "ask_questions", "households"
  add_foreign_key "ask_questions", "users"
  add_foreign_key "ask_questions", "weddings"
  add_foreign_key "event_reminders", "events"
  add_foreign_key "event_reminders", "households"
  add_foreign_key "events", "weddings"
  add_foreign_key "guests", "households"
  add_foreign_key "households", "weddings"
  add_foreign_key "member_invites", "users", column: "invited_by_id"
  add_foreign_key "member_invites", "weddings"
  add_foreign_key "memberships", "users"
  add_foreign_key "memberships", "weddings"
  add_foreign_key "menu_items", "events"
  add_foreign_key "push_subscriptions", "households"
  add_foreign_key "rsvp_changes", "households"
  add_foreign_key "rsvp_changes", "weddings"
  add_foreign_key "sessions", "users"
  add_foreign_key "travel_plans", "guests"
  add_foreign_key "travel_plans", "households"
  add_foreign_key "wedding_exports", "users", column: "requested_by_id"
  add_foreign_key "wedding_exports", "weddings"
end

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

ActiveRecord::Schema[8.1].define(version: 2026_12_07_100004) do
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

  create_table "budget_lines", force: :cascade do |t|
    t.bigint "wedding_id", null: false
    t.string "category", null: false
    t.string "side", default: "both", null: false
    t.bigint "planned_rupees", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["wedding_id", "category", "side"], name: "index_budget_lines_on_wedding_id_and_category_and_side", unique: true
    t.check_constraint "category::text = ANY (ARRAY['venue'::character varying, 'catering'::character varying, 'decor'::character varying, 'photography'::character varying, 'makeup'::character varying, 'mehendi'::character varying, 'music'::character varying, 'pandit'::character varying, 'outfits'::character varying, 'jewellery'::character varying, 'invitations'::character varying, 'gifts'::character varying, 'travel'::character varying, 'other'::character varying]::text[])", name: "budget_lines_category_check"
    t.check_constraint "planned_rupees >= 1 AND planned_rupees <= 1000000000", name: "budget_lines_planned_rupees_check"
    t.check_constraint "side::text = ANY (ARRAY['bride'::character varying, 'groom'::character varying, 'both'::character varying]::text[])", name: "budget_lines_side_check"
  end

  create_table "checklist_tasks", force: :cascade do |t|
    t.bigint "wedding_id", null: false
    t.bigint "event_id"
    t.bigint "vendor_id"
    t.bigint "membership_id"
    t.bigint "done_by_id"
    t.string "title", limit: 200, null: false
    t.text "notes"
    t.date "due_on"
    t.string "side", default: "both", null: false
    t.string "assignee_name", limit: 100
    t.string "template_key"
    t.datetime "done_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["done_by_id"], name: "index_checklist_tasks_on_done_by_id"
    t.index ["event_id"], name: "index_checklist_tasks_on_event_id"
    t.index ["membership_id"], name: "index_checklist_tasks_on_membership_id"
    t.index ["vendor_id"], name: "index_checklist_tasks_on_vendor_id"
    t.index ["wedding_id", "due_on"], name: "index_checklist_tasks_on_wedding_id_and_due_on"
    t.index ["wedding_id", "template_key"], name: "index_checklist_tasks_on_wedding_id_and_template_key", unique: true, where: "(template_key IS NOT NULL)"
    t.check_constraint "side::text = ANY (ARRAY['bride'::character varying, 'groom'::character varying, 'both'::character varying]::text[])", name: "checklist_tasks_side_check"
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
    t.string "dress_code"
    t.text "notes"
    t.integer "position", null: false
    t.boolean "visible_to_guests", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "remind_minutes_before", default: 30, null: false
    t.string "place_id"
    t.index ["wedding_id", "position"], name: "index_events_on_wedding_id_and_position"
    t.index ["wedding_id"], name: "index_events_on_wedding_id"
  end

  create_table "guest_requests", force: :cascade do |t|
    t.bigint "wedding_id", null: false
    t.string "kind", null: false
    t.string "phone", null: false
    t.string "name", null: false
    t.text "note"
    t.bigint "household_id"
    t.string "status", default: "pending", null: false
    t.bigint "decided_by_user_id"
    t.datetime "decided_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["decided_by_user_id"], name: "index_guest_requests_on_decided_by_user_id"
    t.index ["household_id"], name: "index_guest_requests_on_household_id"
    t.index ["wedding_id", "phone"], name: "index_guest_requests_one_pending_per_phone", unique: true, where: "((status)::text = 'pending'::text)"
    t.index ["wedding_id", "status"], name: "index_guest_requests_on_wedding_id_and_status"
  end

  create_table "guest_sessions", force: :cascade do |t|
    t.bigint "wedding_id", null: false
    t.bigint "household_id", null: false
    t.string "phone", null: false
    t.string "user_agent"
    t.string "ip_address"
    t.datetime "last_seen_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["household_id", "phone"], name: "index_guest_sessions_on_household_id_and_phone"
    t.index ["last_seen_at"], name: "index_guest_sessions_on_last_seen_at"
    t.index ["wedding_id"], name: "index_guest_sessions_on_wedding_id"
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
    t.index ["phone"], name: "index_guests_on_phone"
  end

  create_table "households", force: :cascade do |t|
    t.bigint "wedding_id", null: false
    t.string "name", null: false
    t.string "side", default: "both", null: false
    t.string "phone"
    t.text "notes"
    t.string "locale", null: false
    t.datetime "discarded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "response", default: "pending", null: false
    t.datetime "responded_at"
    t.text "dietary_note"
    t.boolean "whatsapp_reminders", default: true, null: false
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

  create_table "payments", force: :cascade do |t|
    t.bigint "wedding_id", null: false
    t.bigint "vendor_id"
    t.bigint "event_id"
    t.string "label", limit: 100, null: false
    t.string "category", null: false
    t.string "side", default: "both", null: false
    t.bigint "amount_rupees", null: false
    t.date "due_on"
    t.date "paid_on"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["event_id"], name: "index_payments_on_event_id"
    t.index ["vendor_id"], name: "index_payments_on_vendor_id"
    t.index ["wedding_id", "paid_on"], name: "index_payments_on_wedding_id_and_paid_on"
    t.check_constraint "amount_rupees >= 1 AND amount_rupees <= 1000000000", name: "payments_amount_rupees_check"
    t.check_constraint "category::text = ANY (ARRAY['venue'::character varying, 'catering'::character varying, 'decor'::character varying, 'photography'::character varying, 'makeup'::character varying, 'mehendi'::character varying, 'music'::character varying, 'pandit'::character varying, 'outfits'::character varying, 'jewellery'::character varying, 'invitations'::character varying, 'gifts'::character varying, 'travel'::character varying, 'other'::character varying]::text[])", name: "payments_category_check"
    t.check_constraint "due_on IS NOT NULL OR paid_on IS NOT NULL", name: "payments_date_check"
    t.check_constraint "side::text = ANY (ARRAY['bride'::character varying, 'groom'::character varying, 'both'::character varying]::text[])", name: "payments_side_check"
  end

  create_table "phone_login_codes", force: :cascade do |t|
    t.bigint "wedding_id", null: false
    t.string "phone", null: false
    t.string "code_digest"
    t.string "salt"
    t.datetime "expires_at", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["wedding_id", "phone"], name: "index_phone_login_codes_on_wedding_id_and_phone"
  end

  create_table "push_subscriptions", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.string "endpoint", limit: 2000, null: false
    t.string "p256dh", null: false
    t.string "auth", null: false
    t.string "locale", default: "en", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "guest_session_id"
    t.index ["endpoint"], name: "index_push_subscriptions_on_endpoint", unique: true
    t.index ["guest_session_id"], name: "index_push_subscriptions_on_guest_session_id"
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

  create_table "solid_cable_messages", force: :cascade do |t|
    t.binary "channel", null: false
    t.binary "payload", null: false
    t.datetime "created_at", null: false
    t.bigint "channel_hash", null: false
    t.index ["channel_hash"], name: "index_solid_cable_messages_on_channel_hash"
    t.index ["created_at"], name: "index_solid_cable_messages_on_created_at"
  end

  create_table "solid_cache_entries", force: :cascade do |t|
    t.binary "key", null: false
    t.binary "value", null: false
    t.datetime "created_at", null: false
    t.bigint "key_hash", null: false
    t.integer "byte_size", null: false
    t.index ["byte_size"], name: "index_solid_cache_entries_on_byte_size"
    t.index ["key_hash", "byte_size"], name: "index_solid_cache_entries_on_key_hash_and_byte_size"
    t.index ["key_hash"], name: "index_solid_cache_entries_on_key_hash", unique: true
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

  create_table "vendor_events", force: :cascade do |t|
    t.bigint "vendor_id", null: false
    t.bigint "event_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["event_id"], name: "index_vendor_events_on_event_id"
    t.index ["vendor_id", "event_id"], name: "index_vendor_events_on_vendor_id_and_event_id", unique: true
  end

  create_table "vendors", force: :cascade do |t|
    t.bigint "wedding_id", null: false
    t.string "name", limit: 100, null: false
    t.string "category", null: false
    t.string "contact_name", limit: 100
    t.string "phone"
    t.text "notes"
    t.string "side", default: "both", null: false
    t.string "status", default: "considering", null: false
    t.bigint "agreed_rupees"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["wedding_id", "category"], name: "index_vendors_on_wedding_id_and_category"
    t.check_constraint "agreed_rupees IS NULL OR agreed_rupees >= 1 AND agreed_rupees <= 1000000000", name: "vendors_agreed_rupees_check"
    t.check_constraint "category::text = ANY (ARRAY['venue'::character varying, 'catering'::character varying, 'decor'::character varying, 'photography'::character varying, 'makeup'::character varying, 'mehendi'::character varying, 'music'::character varying, 'pandit'::character varying, 'outfits'::character varying, 'jewellery'::character varying, 'invitations'::character varying, 'gifts'::character varying, 'travel'::character varying, 'other'::character varying]::text[])", name: "vendors_category_check"
    t.check_constraint "side::text = ANY (ARRAY['bride'::character varying, 'groom'::character varying, 'both'::character varying]::text[])", name: "vendors_side_check"
    t.check_constraint "status::text = ANY (ARRAY['considering'::character varying, 'booked'::character varying, 'dropped'::character varying]::text[])", name: "vendors_status_check"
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
    t.string "invite_token", null: false
    t.text "address"
    t.string "place_id"
    t.index ["discarded_at"], name: "index_weddings_on_discarded_at"
    t.index ["invite_token"], name: "index_weddings_on_invite_token", unique: true
    t.index ["slug"], name: "index_weddings_on_slug", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "ask_questions", "households"
  add_foreign_key "ask_questions", "users"
  add_foreign_key "ask_questions", "weddings"
  add_foreign_key "budget_lines", "weddings"
  add_foreign_key "checklist_tasks", "events", on_delete: :nullify
  add_foreign_key "checklist_tasks", "memberships", on_delete: :nullify
  add_foreign_key "checklist_tasks", "users", column: "done_by_id", on_delete: :nullify
  add_foreign_key "checklist_tasks", "vendors", on_delete: :nullify
  add_foreign_key "checklist_tasks", "weddings"
  add_foreign_key "event_reminders", "events"
  add_foreign_key "event_reminders", "households"
  add_foreign_key "events", "weddings"
  add_foreign_key "guest_requests", "households"
  add_foreign_key "guest_requests", "users", column: "decided_by_user_id", on_delete: :nullify
  add_foreign_key "guest_requests", "weddings"
  add_foreign_key "guest_sessions", "households"
  add_foreign_key "guest_sessions", "weddings"
  add_foreign_key "guests", "households"
  add_foreign_key "households", "weddings"
  add_foreign_key "member_invites", "users", column: "invited_by_id"
  add_foreign_key "member_invites", "weddings"
  add_foreign_key "memberships", "users"
  add_foreign_key "memberships", "weddings"
  add_foreign_key "menu_items", "events"
  add_foreign_key "payments", "events", on_delete: :nullify
  add_foreign_key "payments", "vendors"
  add_foreign_key "payments", "weddings"
  add_foreign_key "phone_login_codes", "weddings"
  add_foreign_key "push_subscriptions", "guest_sessions", on_delete: :cascade
  add_foreign_key "push_subscriptions", "households"
  add_foreign_key "rsvp_changes", "households"
  add_foreign_key "rsvp_changes", "weddings"
  add_foreign_key "sessions", "users"
  add_foreign_key "solid_queue_batch_executions", "solid_queue_batches", column: "batch_id", on_delete: :cascade
  add_foreign_key "solid_queue_batch_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "travel_plans", "guests"
  add_foreign_key "travel_plans", "households"
  add_foreign_key "vendor_events", "events", on_delete: :cascade
  add_foreign_key "vendor_events", "vendors", on_delete: :cascade
  add_foreign_key "vendors", "weddings"
  add_foreign_key "wedding_exports", "users", column: "requested_by_id"
  add_foreign_key "wedding_exports", "weddings"
end

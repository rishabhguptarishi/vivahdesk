require "rails_helper"

RSpec.describe PurgeWeddingJob do
  include ActiveSupport::Testing::TimeHelpers
  include ActiveJob::TestHelper

  def build_wedding(title)
    wedding = create(:wedding, title:)
    user = create(:user)
    create(:membership, user:, wedding:)
    MemberInvite.create!(wedding:, invited_by: user, email: "x@example.com", role: "organizer",
                         token_digest: SecureRandom.hex(8), expires_at: 1.day.from_now)
    create(:menu_item, event: create(:event, wedding:))
    create(:menu_item, event: create(:event, wedding:))
    vendor = create(:vendor, wedding:)
    vendor.events << wedding.events.first
    create(:payment, wedding:, vendor:, event: wedding.events.first)
    create(:budget_line, wedding:)
    create(:checklist_task, wedding:, event: wedding.events.first, vendor:, membership: wedding.memberships.first, done_by: user)
    vendor.files.attach(io: StringIO.new("quote"), filename: "quote.pdf", content_type: "application/pdf")
    household = create(:household, wedding:)
    guest = create(:guest, household:)
    create(:travel_plan, household:)
    create(:travel_plan, household:, guest:)
    PushSubscription.create!(household:, endpoint: "https://fcm.googleapis.com/fcm/send/#{SecureRandom.hex(4)}", p256dh: "p" * 87, auth: "a" * 22)
    create(:event_reminder, event: wedding.events.first, household:)
    AskQuestion.create!(wedding:, household:, question: "When?", answer: "Soon", status: "answered")
    AskQuestion.create!(wedding:, user:, question: "Who?", answer: "All", status: "answered")
    RsvpChange.create!(wedding:, household:, kind: "token_regenerated", actor_label: "x")
    RsvpChange.create!(wedding:, household:, kind: "response", actor_label: "x", old_value: "pending", new_value: "attending")
    add_guest_login_rows(wedding, household)
    wedding.cover_image.attach(io: StringIO.new("img"), filename: "c.png", content_type: "image/png")
    WeddingExport.create!(wedding:, requested_by: user).tap do |export|
      export.archive.attach(io: StringIO.new("zip"), filename: "a.zip", content_type: "application/zip")
    end
    wedding
  end

  # Raw SQL: the guest login models arrive in later tasks.
  def add_guest_login_rows(wedding, household)
    connection = ActiveRecord::Base.connection
    now = connection.quote(Time.current)
    wid = wedding.id
    connection.execute("INSERT INTO phone_login_codes (wedding_id, phone, expires_at, created_at, updated_at) VALUES (#{wid}, '+919876543210', #{now}, #{now}, #{now})")
    connection.execute("INSERT INTO guest_sessions (wedding_id, household_id, phone, last_seen_at, created_at, updated_at) VALUES (#{wid}, #{household.id}, '+919876543210', #{now}, #{now}, #{now})")
    connection.execute("INSERT INTO guest_requests (wedding_id, kind, phone, name, created_at, updated_at) VALUES (#{wid}, 'join', '+919876543210', 'Raj', #{now}, #{now})")
  end

  # One table per count below. Keep in step with `counts`.
  COUNTED_TABLES = {
    memberships: "memberships", invites: "member_invites", events: "events", menu_items: "menu_items",
    households: "households", guests: "guests", travel_plans: "travel_plans",
    push_subscriptions: "push_subscriptions", event_reminders: "event_reminders",
    ask_questions: "ask_questions", phone_login_codes: "phone_login_codes",
    guest_sessions: "guest_sessions", guest_requests: "guest_requests", changes: "rsvp_changes", exports: "wedding_exports",
    vendors: "vendors", vendor_events: "vendor_events", payments: "payments", budget_lines: "budget_lines", checklist_tasks: "checklist_tasks"
  }.freeze

  def table_count(table, wedding)
    ActiveRecord::Base.connection.select_value("SELECT COUNT(*) FROM #{table} WHERE wedding_id = #{wedding.id}")
  end

  def counts(wedding)
    { memberships: Membership.where(wedding_id: wedding.id).count,
      invites: MemberInvite.where(wedding_id: wedding.id).count,
      events: Event.where(wedding_id: wedding.id).count,
      menu_items: MenuItem.joins(:event).where(events: { wedding_id: wedding.id }).count,
      households: Household.where(wedding_id: wedding.id).count,
      guests: Guest.joins(:household).where(households: { wedding_id: wedding.id }).count,
      travel_plans: TravelPlan.joins(:household).where(households: { wedding_id: wedding.id }).count,
      push_subscriptions: PushSubscription.joins(:household).where(households: { wedding_id: wedding.id }).count,
      event_reminders: EventReminder.where(event_id: Event.where(wedding_id: wedding.id).select(:id)).count,
      ask_questions: AskQuestion.where(wedding_id: wedding.id).count,
      phone_login_codes: table_count("phone_login_codes", wedding),
      guest_sessions: table_count("guest_sessions", wedding),
      guest_requests: table_count("guest_requests", wedding),
      changes: RsvpChange.where(wedding_id: wedding.id).count,
      exports: WeddingExport.where(wedding_id: wedding.id).count,
      vendors: Vendor.where(wedding_id: wedding.id).count,
      vendor_events: VendorEvent.where(vendor_id: Vendor.where(wedding_id: wedding.id).select(:id)).count,
      payments: Payment.where(wedding_id: wedding.id).count,
      budget_lines: BudgetLine.where(wedding_id: wedding.id).count,
      checklist_tasks: ChecklistTask.where(wedding_id: wedding.id).count,
      wedding: Wedding.where(id: wedding.id).count }
  end

  it "counts every table that holds wedding data, so a new table cannot be forgotten" do
    connection = ActiveRecord::Base.connection
    owned = connection.tables.select do |table|
      (connection.columns(table).map(&:name) & %w[wedding_id household_id event_id guest_id]).any?
    end
    expect(owned - COUNTED_TABLES.values).to be_empty,
      "Add these tables to Wedding#purge_now! and this spec's counts: #{(owned - COUNTED_TABLES.values).join(', ')}"
    expect(COUNTED_TABLES.keys).to match_array(counts(create(:wedding)).keys - %i[wedding])
  end

  it "purges a wedding discarded 15 days ago: every row and stored file, nothing else" do
    doomed = build_wedding("Doomed")
    other = build_wedding("Other")
    # Its export is past 24 hours by day 15, so the job rightly removes that one.
    before_other = counts(other).except(:exports)
    doomed.soft_delete!

    travel_to(15.days.from_now) { perform_enqueued_jobs { described_class.perform_now } }

    expect(counts(doomed).values.uniq).to eq([ 0 ])
    expect(counts(other).except(:exports)).to eq(before_other)
    # Only the other wedding's cover remains (its export archive had also expired).
    # The other wedding's cover and vendor quote remain; the doomed vendor's file is gone.
    expect(ActiveStorage::Blob.pluck(:filename).map(&:to_s)).to match_array([ "c.png", "quote.pdf" ])
    expect(ActiveStorage::Attachment.where(record_type: "Vendor").count).to eq(1)
    expect(ActiveStorage::Attachment.where(record_type: "Wedding", record_id: other.id).count).to eq(1)
  end

  it "leaves a wedding discarded 13 days ago and a kept wedding alone" do
    young = build_wedding("Young")
    kept = build_wedding("Kept")
    young.soft_delete!
    travel_to(13.days.from_now) { described_class.perform_now }
    expect(Wedding.where(id: [ young.id, kept.id ]).count).to eq(2)
  end

  it "continues past a failure on one wedding" do
    first = build_wedding("First")
    second = build_wedding("Second")
    [ first, second ].each(&:soft_delete!)
    allow_any_instance_of(Wedding).to receive(:purge_now!).and_wrap_original do |original, *args|
      raise "boom" if original.receiver.id == first.id

      original.call(*args)
    end
    allow(Rails.logger).to receive(:error)

    travel_to(15.days.from_now) { perform_enqueued_jobs { described_class.perform_now } }

    expect(Wedding.where(id: first.id)).to exist
    expect(Wedding.where(id: second.id)).not_to exist
    expect(Rails.logger).to have_received(:error).with(/#{first.id}.*boom/m)
  end

  it "purges expired exports (row and file) but not live ones" do
    wedding = build_wedding("Exports")
    live = WeddingExport.create!(wedding:, requested_by: wedding.users.first)
    expired = wedding.wedding_exports.first
    expect(expired.archive).to be_attached

    travel_to(25.hours.from_now) do
      live.update_columns(expires_at: 1.hour.from_now)
      perform_enqueued_jobs { described_class.perform_now }
    end

    expect(WeddingExport.where(id: expired.id)).not_to exist
    expect(WeddingExport.where(id: live.id)).to exist
    expect(ActiveStorage::Blob.where(filename: "a.zip")).not_to exist
  end

  it "purges each stored file as its own job: a failing one stays findable, the others go" do
    wedding = build_wedding("Files")
    wedding.wedding_exports.first.update_columns(expires_at: 1.day.from_now)
    second = WeddingExport.create!(wedding:, requested_by: wedding.users.first)
    second.archive.attach(io: StringIO.new("zip2"), filename: "b.zip", content_type: "application/zip")
    wedding.soft_delete!
    failing = ActiveStorage::Blob.find_by!(filename: "a.zip")
    keys = ActiveStorage::Blob.where.not(id: failing.id).map(&:key)
    allow_any_instance_of(ActiveStorage::Blob).to receive(:delete).and_wrap_original do |original, *args|
      raise "storage down" if original.receiver.id == failing.id

      original.call(*args)
    end

    travel_to(15.days.from_now) { described_class.perform_now }
    jobs = queue_adapter.enqueued_jobs.select { |job| job["job_class"] == "PurgeStoredFileJob" }
    # The sweep (blobs are 15 days old by then) may enqueue the same blobs again; that is harmless.
    expect(jobs.flat_map { |job| job["arguments"] }.uniq.size).to eq(4)
    queue_adapter.enqueued_jobs.clear
    jobs.each { |job| ActiveJob::Base.execute(job) }

    expect(ActiveStorage::Blob.pluck(:id)).to eq([ failing.id ])
    keys.each { |key| expect(ActiveStorage::Blob.service.exist?(key)).to be(false) }
    expect(PurgeStoredFileJob).to have_been_enqueued.with(failing.id).at_least(:once)
  end

  it "sweeps unattached blobs older than 2 days, never fresh or attached ones" do
    wedding = create(:wedding)
    wedding.cover_image.attach(io: StringIO.new("img"), filename: "c.png", content_type: "image/png")
    old = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("old"), filename: "old.txt")
    fresh = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("new"), filename: "new.txt")
    old.update_columns(created_at: 3.days.ago)
    wedding.cover_image.blob.update_columns(created_at: 3.days.ago)

    perform_enqueued_jobs { described_class.perform_now }

    expect(ActiveStorage::Blob.where(id: old.id)).not_to exist
    expect(ActiveStorage::Blob.where(id: fresh.id)).to exist
    expect(wedding.reload.cover_image).to be_attached
  end

  it "is scheduled daily in production" do
    config = YAML.safe_load(ERB.new(Rails.root.join("config/recurring.yml").read).result, aliases: true)
    expect(config.dig("production", "purge_deleted_weddings")).to include("class" => "PurgeWeddingJob", "schedule" => "every day at 3am")
  end
end

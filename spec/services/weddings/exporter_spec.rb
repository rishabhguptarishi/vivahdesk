require "rails_helper"
require "csv"

RSpec.describe Weddings::Exporter do
  let(:wedding) { create(:wedding, title: "Asha & Ravi") }
  let(:event) { create(:event, wedding:, name: "=cmd|calc") }
  let(:household) { create(:household, wedding:, name: "शर्मा परिवार") }
  let!(:guest) { create(:guest, household:, name: "राज शर्मा") }

  before do
    event
    create(:menu_item, event:, name: "=SUM(1)", course: "starters", diet: "jain")
    household.update!(response: "attending", dietary_note: "=nuts")
    create(:travel_plan, household:, guest:, station: "=cmd|calc")
    wedding.cover_image.attach(io: StringIO.new("img"), filename: "cover.png", content_type: "image/png")
  end

  def entries
    path = described_class.call(wedding)
    Zip::File.open(path.to_s) { |zip| zip.entries.to_h { |e| [ e.name, e.get_input_stream.read.force_encoding("UTF-8") ] } }
  ensure
    FileUtils.rm_rf(path.dirname) if path
  end

  it "returns a zip with every data file and the cover image" do
    expect(entries.keys).to contain_exactly("events.csv", "menu_items.csv", "households.csv", "guests.csv", "travel_plans.csv",
                                            "rsvp_changes.csv", "push_subscriptions.csv", "event_reminders.csv", "ask_questions.csv", "guest_requests.csv", "vendors.csv", "vendor_events.csv", "payments.csv", "budget_lines.csv", "checklist_tasks.csv", "wedding.json", "cover.png")
  end

  it "exports push subscriptions with the endpoint host only, never keys or the full endpoint" do
    PushSubscription.create!(household:, endpoint: "https://fcm.googleapis.com/secret-path", p256dh: "KEYP256", auth: "KEYAUTH")
    csv = entries["push_subscriptions.csv"]
    row = CSV.parse(csv.delete_prefix("\uFEFF"), headers: true).first
    expect(row.to_h).to include("household_name" => "शर्मा परिवार", "endpoint_host" => "fcm.googleapis.com")
    expect(row["created_at"]).to be_present
    expect(csv).not_to include("secret-path", "KEYP256", "KEYAUTH")
  end

  it "exports sent reminders by event and household name" do
    create(:event_reminder, event:, household:, channel: "whatsapp", sent_at: Time.utc(2027, 2, 10, 12, 30))
    rows = CSV.parse(entries["event_reminders.csv"].delete_prefix("\uFEFF"), headers: true)
    expect(rows.headers).to eq(%w[event_name household_name channel sent_at])
    expect(rows.first.to_h).to include("event_name" => "'=cmd|calc", "household_name" => "शर्मा परिवार", "channel" => "whatsapp")
    expect(rows.first["sent_at"]).to be_present
  end

  it "exports this wedding's guest requests, guarding formulas" do
    create(:guest_request, wedding:, kind: "join", name: "=evil", phone: "+919811100001", note: "hi")
    create(:guest_request)
    rows = CSV.parse(entries["guest_requests.csv"].delete_prefix("\uFEFF"), headers: true)
    expect(rows.headers).to eq(%w[kind name phone note status created_at decided_at])
    expect(rows.size).to eq(1)
    expect(rows.first.to_h).to include("kind" => "join", "name" => "'=evil", "phone" => "'+919811100001", "note" => "hi", "status" => "pending")
  end

  it "has no per-event rsvps file" do
    expect(entries.keys).not_to include("rsvps.csv")
  end

  it "exports the family response, members and travel plans" do
    houses = CSV.parse(entries["households.csv"].delete_prefix("\uFEFF"), headers: true)
    expect(houses.headers).to include("response", "responded_at", "dietary_note", "whatsapp_reminders")
    expect(houses.headers).not_to include("seats_allowed", "events")
    expect(houses.first.to_h).to include("response" => "attending", "dietary_note" => "'=nuts")
    members = CSV.parse(entries["guests.csv"].delete_prefix("\uFEFF"), headers: true)
    expect(members.headers).to include("relation", "main_contact", "added_by_guest", "reviewed_at")
    expect(members.headers).not_to include("meal_preference", "dietary_notes")
    plans = CSV.parse(entries["travel_plans.csv"].delete_prefix("\uFEFF"), headers: true)
    expect(plans.first.to_h).to include("household_id" => household.id.to_s, "guest_id" => guest.id.to_s)
  end

  it "keeps Hindi names intact" do
    rows = CSV.parse(entries["guests.csv"].delete_prefix("﻿"), headers: true)
    expect(rows.first["name"]).to eq("राज शर्मा")
    expect(entries["households.csv"]).to include("शर्मा परिवार")
  end

  it "exports remind_minutes_before with the events" do
    event.update!(remind_minutes_before: 90)
    rows = CSV.parse(entries["events.csv"].delete_prefix("\uFEFF"), headers: true)
    expect(rows.first["remind_minutes_before"]).to eq("90")
  end

  it "exports place_id with the events and no map_url" do
    event.update!(address: "Rose Garden, Jaipur", place_id: "ChIJabc")
    rows = CSV.parse(entries["events.csv"].delete_prefix("\uFEFF"), headers: true)
    expect(rows.headers).to include("place_id")
    expect(rows.headers).not_to include("map_url")
    expect(rows.first["place_id"]).to eq("ChIJabc")
  end

  it "guards formula cells" do
    expect(entries["events.csv"]).to include("'=cmd|calc")
    expect(entries["travel_plans.csv"]).to include("'=cmd|calc")
  end

  it "exports menu items with the formula guard" do
    rows = CSV.parse(entries["menu_items.csv"].delete_prefix("\uFEFF"), headers: true)
    expect(rows.headers).to eq(%w[id event_id course name diet position])
    expect(rows.first.to_h).to include("event_id" => event.id.to_s, "course" => "starters", "name" => "'=SUM(1)", "diet" => "jain")
  end

  it "exports the Ask log with asker type, question, answer and status, guarding formulas" do
    AskQuestion.create!(wedding:, household:, question: "=SUM(A1) when is haldi?", answer: "On the 10th.", status: "answered")
    AskQuestion.create!(wedding:, user: create(:user), question: "Who is coming?", answer: "+cmd", status: "failed")
    rows = CSV.parse(entries["ask_questions.csv"].delete_prefix("\uFEFF"), headers: true)
    expect(rows.headers).to eq(%w[created_at asker_type question answer status])
    expect(rows.map { |r| r.to_h.slice("asker_type", "status") }).to eq([ { "asker_type" => "guest", "status" => "answered" }, { "asker_type" => "organizer", "status" => "failed" } ])
    expect(rows[0]["question"]).to start_with("'=")
    expect(rows[1]["answer"]).to start_with("'+")
  end

  it "includes the wedding address and place in the JSON" do
    wedding.update!(address: "Taj Falaknuma, Hyderabad", place_id: "ChIJ123")
    json = JSON.parse(entries["wedding.json"])
    expect(json).to include("address" => "Taj Falaknuma, Hyderabad", "place_id" => "ChIJ123")
  end

  it "describes the wedding as JSON without guest link tokens" do
    json = JSON.parse(entries["wedding.json"])
    expect(json).to include("title" => "Asha & Ravi", "slug" => wedding.slug)
    expect(entries["households.csv"].lines.first).not_to include("token", "link_shared_at")
    expect(entries["households.csv"]).not_to include("/i/")
  end

  it "names the cover entry fixed, so a hostile file name cannot collide with a csv" do
    wedding.cover_image.attach(io: StringIO.new("img"), filename: "guests.csv", content_type: "image/png")
    expect(entries.keys).to contain_exactly("events.csv", "menu_items.csv", "households.csv", "guests.csv", "travel_plans.csv",
                                            "rsvp_changes.csv", "push_subscriptions.csv", "event_reminders.csv", "ask_questions.csv", "guest_requests.csv", "vendors.csv", "vendor_events.csv", "payments.csv", "budget_lines.csv", "checklist_tasks.csv", "wedding.json", "cover.csv")
    expect(entries["guests.csv"]).to include("राज शर्मा")
  end

  it "omits the cover image when none is attached" do
    wedding.cover_image.purge
    expect(entries.keys).not_to include("cover.png")
  end

  describe "planning data" do
    let!(:vendor) { create(:vendor, wedding:, name: "=Evil Decor", category: "decor", side: "groom", status: "dropped", agreed_rupees: 150_000, notes: "+note") }

    before do
      vendor.files.attach(io: StringIO.new("quote-bytes"), filename: "quote.pdf", content_type: "application/pdf")
      VendorEvent.create!(vendor:, event:)
      create(:payment, wedding:, vendor:, event:, label: "@Advance", amount_rupees: 50_000, due_on: Date.new(2027, 1, 5), paid_on: Date.new(2027, 1, 6), side: "bride")
      create(:budget_line, wedding:, category: "decor", side: "groom", planned_rupees: 200_000)
      create(:checklist_task, wedding:, event:, vendor:, title: "-Book band", assignee_name: "Asha", template_key: "book_band", due_on: Date.new(2027, 1, 1), done_at: Time.utc(2027, 1, 2))
      create(:vendor)
      create(:payment)
      create(:budget_line)
      create(:checklist_task)
    end

    def rows(name) = CSV.parse(entries[name].delete_prefix("\uFEFF"), headers: true)

    it "exports vendors with every column, dropped ones included, guarding formulas" do
      table = rows("vendors.csv")
      expect(table.headers).to eq(Vendor.column_names)
      expect(table.size).to eq(1)
      expect(table.first.to_h).to include("id" => vendor.id.to_s, "name" => "'=Evil Decor", "category" => "decor", "side" => "groom",
                                          "status" => "dropped", "agreed_rupees" => "150000", "notes" => "'+note")
    end

    it "exports vendor and event links" do
      table = rows("vendor_events.csv")
      expect(table.headers).to eq(VendorEvent.column_names)
      expect(table.map { |r| r.to_h.slice("vendor_id", "event_id") }).to eq([ { "vendor_id" => vendor.id.to_s, "event_id" => event.id.to_s } ])
    end

    it "exports this wedding's payments, budget lines and tasks with every column" do
      payments = rows("payments.csv")
      expect(payments.headers).to eq(Payment.column_names)
      expect(payments.size).to eq(1)
      expect(payments.first.to_h).to include("label" => "'@Advance", "amount_rupees" => "50000", "side" => "bride", "paid_on" => "2027-01-06",
                                             "vendor_id" => vendor.id.to_s, "event_id" => event.id.to_s)
      lines = rows("budget_lines.csv")
      expect(lines.headers).to eq(BudgetLine.column_names)
      expect(lines.map { |r| r.to_h.slice("category", "side", "planned_rupees") }).to eq([ { "category" => "decor", "side" => "groom", "planned_rupees" => "200000" } ])
      tasks = rows("checklist_tasks.csv")
      expect(tasks.headers).to eq(ChecklistTask.column_names)
      expect(tasks.size).to eq(1)
      expect(tasks.first.to_h).to include("title" => "'-Book band", "assignee_name" => "Asha", "template_key" => "book_band", "due_on" => "2027-01-01",
                                          "vendor_id" => vendor.id.to_s)
      expect(tasks.first["done_at"]).to be_present
    end

    it "adds each vendor file as vendor_files/<vendor_id>-<filename>" do
      expect(entries["vendor_files/#{vendor.id}-quote.pdf"]).to eq("quote-bytes")
    end

    it "keeps two files with the same name apart" do
      vendor.files.attach(io: StringIO.new("second"), filename: "quote.pdf", content_type: "application/pdf")
      expect(entries.keys.grep(/vendor_files/).size).to eq(2)
    end

    it "keeps a hostile file name inside vendor_files" do
      vendor.files.attach(io: StringIO.new("x"), filename: "../guests.csv", content_type: "image/png")
      names = entries.keys.grep(/vendor_files/)
      expect(names).to all(match(%r{\Avendor_files/#{vendor.id}-[^/]+\z}))
      expect(names.size).to eq(2)
    end
  end
end

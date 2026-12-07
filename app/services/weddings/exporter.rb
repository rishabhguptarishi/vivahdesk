require "csv"
require "json"
require "zip"
require "tmpdir"

module Weddings
  # Builds a zip of everything stored for a wedding. Returns the zip's Pathname;
  # the caller removes its directory when done. Every CSV cell goes through the
  # same formula-injection guard as the guest list export.
  class Exporter
    BOM = "﻿".freeze

    def self.call(wedding) = new(wedding).call

    def initialize(wedding)
      @wedding = wedding
    end

    def call
      path = Pathname(Dir.mktmpdir("wedding-export")).join("#{@wedding.slug}.zip")
      Zip::OutputStream.open(path.to_s) do |zip|
        add(zip, "events.csv", csv(*events))
        add(zip, "menu_items.csv", csv(*menu_items))
        add(zip, "households.csv", csv(*households))
        add(zip, "guests.csv", csv(*guests))
        add(zip, "travel_plans.csv", csv(*travel_plans))
        add(zip, "rsvp_changes.csv", csv(*rsvp_changes))
        add(zip, "push_subscriptions.csv", csv(*push_subscriptions))
        add(zip, "event_reminders.csv", csv(*event_reminders))
        add(zip, "ask_questions.csv", csv(*ask_questions))
        add(zip, "guest_requests.csv", csv(*guest_requests))
        add(zip, "vendors.csv", csv(*vendors))
        add(zip, "vendor_events.csv", csv(*vendor_events))
        add(zip, "payments.csv", csv(*payments))
        add(zip, "budget_lines.csv", csv(*budget_lines))
        add(zip, "checklist_tasks.csv", csv(*checklist_tasks))
        add_vendor_files(zip)
        add(zip, "wedding.json", JSON.pretty_generate(wedding_json))
        add(zip, "cover#{File.extname(@wedding.cover_image.filename.to_s)}", @wedding.cover_image.download) if @wedding.cover_image.attached?
      end
      path
    end

    private

    def add(zip, name, data)
      zip.put_next_entry(name)
      zip.write(data)
    end

    def csv(header, rows)
      BOM + CSV.generate do |out|
        out << header
        rows.each { |row| out << Guests::CsvExport.guard(row) }
      end
    end

    def events
      cols = %w[id name kind starts_at ends_at venue_name address place_id dress_code notes position visible_to_guests remind_minutes_before]
      [ cols, Event.where(wedding_id: @wedding.id).order(:position, :id).map { |e| cols.map { |c| e[c] } } ]
    end

    def menu_items
      cols = %w[id event_id course name diet position]
      scope = MenuItem.where(event_id: Event.where(wedding_id: @wedding.id).select(:id))
      [ cols, scope.order(:id).map { |item| cols.map { |c| item[c] } } ]
    end

    def households
      cols = %w[id name side phone notes response responded_at dietary_note whatsapp_reminders locale discarded_at]
      [ cols, Household.where(wedding_id: @wedding.id).order(:id).map { |h| cols.map { |c| h[c] } } ]
    end

    def guests
      cols = %w[id household_id household_name name age_group relation main_contact added_by_guest reviewed_at phone]
      scope = Guest.joins(:household).where(households: { wedding_id: @wedding.id }).includes(:household)
      rows = scope.order(:id).map do |g|
        [ g.id, g.household_id, g.household.name, g.name, g.age_group, g.relation, g.main_contact, g.added_by_guest,
          g.reviewed_at, g.phone ]
      end
      [ cols, rows ]
    end

    # One row per plan; a blank guest_id is the family plan.
    def travel_plans
      cols = %w[household_id guest_id arrival_on arrival_time departure_on departure_time transport_mode
                transport_number station needs_parking]
      scope = TravelPlan.joins(:household).where(households: { wedding_id: @wedding.id })
      [ cols, scope.order(:id).map { |plan| cols.map { |c| plan[c] } } ]
    end

    def rsvp_changes
      cols = %w[id household_id kind actor_label old_value new_value created_at]
      rows = RsvpChange.where(wedding_id: @wedding.id).order(:id).map { |c| cols.map { |name| c[name] } }
      [ cols, rows ]
    end

    # Never the keys or the full endpoint (it is a bearer address for the device).
    def push_subscriptions
      cols = %w[household_name created_at endpoint_host]
      scope = PushSubscription.joins(:household).where(households: { wedding_id: @wedding.id }).includes(:household)
      [ cols, scope.order(:id).map { |s| [ s.household.name, s.created_at, s.endpoint_host ] } ]
    end

    def event_reminders
      cols = %w[event_name household_name channel sent_at]
      scope = EventReminder.joins(:event, :household).where(events: { wedding_id: @wedding.id }).includes(:event, :household)
      [ cols, scope.order(:id).map { |r| [ r.event.name, r.household.name, r.channel, r.sent_at ] } ]
    end

    def ask_questions
      cols = %w[created_at asker_type question answer status]
      rows = AskQuestion.where(wedding_id: @wedding.id).order(:id).map { |q| [ q.created_at, q.asker_type, q.question, q.answer, q.status ] }
      [ cols, rows ]
    end

    def guest_requests
      cols = %w[kind name phone note status created_at decided_at]
      rows = GuestRequest.where(wedding_id: @wedding.id).order(:id).map { |r| cols.map { |c| r[c] } }
      [ cols, rows ]
    end

    # Every column, dropped vendors included.
    def vendors
      table_rows(Vendor.where(wedding_id: @wedding.id))
    end

    def vendor_events
      table_rows(VendorEvent.where(vendor_id: Vendor.where(wedding_id: @wedding.id).select(:id)))
    end

    def payments
      table_rows(Payment.where(wedding_id: @wedding.id))
    end

    def budget_lines
      table_rows(BudgetLine.where(wedding_id: @wedding.id))
    end

    def checklist_tasks
      table_rows(ChecklistTask.where(wedding_id: @wedding.id))
    end

    def table_rows(scope)
      cols = scope.klass.column_names
      [ cols, scope.order(:id).map { |record| cols.map { |c| record[c] } } ]
    end

    # The id prefix keeps equal file names of different vendors apart; the
    # sanitized name cannot contain a path separator.
    def add_vendor_files(zip)
      used = Set.new
      ActiveStorage::Attachment.where(record_type: "Vendor", name: "files",
                                      record_id: Vendor.where(wedding_id: @wedding.id).select(:id))
                               .includes(:blob).order(:id).each do |file|
        name = "vendor_files/#{file.record_id}-#{file.blob.filename.sanitized}"
        name = "vendor_files/#{file.record_id}-#{file.id}-#{file.blob.filename.sanitized}" unless used.add?(name)
        add(zip, name, file.blob.download)
      end
    end

    def wedding_json
      @wedding.attributes.slice("title", "slug", "time_zone", "default_locale", "starts_on", "ends_on",
                                "rsvp_deadline_on", "address", "place_id", "bride_side_label", "groom_side_label", "whatsapp_template",
                                "created_at")
    end
  end
end

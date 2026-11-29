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
        add(zip, "households.csv", csv(*households))
        add(zip, "guests.csv", csv(*guests))
        add(zip, "rsvps.csv", csv(*rsvps))
        add(zip, "rsvp_changes.csv", csv(*rsvp_changes))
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
      cols = %w[id name kind starts_at ends_at venue_name address map_url dress_code notes position visible_to_guests]
      [ cols, Event.where(wedding_id: @wedding.id).order(:position, :id).map { |e| cols.map { |c| e[c] } } ]
    end

    def households
      cols = %w[id name side phone notes seats_allowed locale link_shared_at discarded_at]
      names = Event.where(wedding_id: @wedding.id).pluck(:id, :name).to_h
      invited = EventInvitation.joins(:household).where(households: { wedding_id: @wedding.id })
                               .order(:event_id).pluck(:household_id, :event_id).group_by(&:first)
      rows = Household.where(wedding_id: @wedding.id).order(:id).map do |h|
        cols.map { |c| h[c] } + [ (invited[h.id] || []).map { |_, event_id| names[event_id] }.join(";") ]
      end
      [ cols + [ "events" ], rows ]
    end

    def guests
      cols = %w[id household_id household_name name age_group meal_preference dietary_notes phone]
      scope = Guest.joins(:household).where(households: { wedding_id: @wedding.id }).includes(:household)
      rows = scope.order(:id).map do |g|
        [ g.id, g.household_id, g.household.name, g.name, g.age_group, g.meal_preference, g.dietary_notes, g.phone ]
      end
      [ cols, rows ]
    end

    def rsvps
      cols = %w[guest_id guest_name event_id event_name status source responded_at last_changed_by]
      scope = Rsvp.joins(:event).where(events: { wedding_id: @wedding.id }).includes(:guest, :event)
      rows = scope.order(:id).map do |r|
        [ r.guest_id, r.guest.name, r.event_id, r.event.name, r.status, r.source, r.responded_at, r.last_changed_by ]
      end
      [ cols, rows ]
    end

    def rsvp_changes
      cols = %w[id household_id rsvp_id kind actor_label old_value new_value created_at]
      rows = RsvpChange.where(wedding_id: @wedding.id).order(:id).map { |c| cols.map { |name| c[name] } }
      [ cols, rows ]
    end

    def wedding_json
      @wedding.attributes.slice("title", "slug", "time_zone", "default_locale", "starts_on", "ends_on",
                                "rsvp_deadline_on", "bride_side_label", "groom_side_label", "whatsapp_template",
                                "created_at")
    end
  end
end

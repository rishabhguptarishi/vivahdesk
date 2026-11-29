module Ask
  module Tools
    # What an organizer's Ask can look up. Every query starts from the wedding
    # the engine was built for; there is no way to name another one.
    class Organizer < Base
      FIND_LIMIT = 20
      DATE_RANGE = { from: param(:date, "First day to include; omit for no lower limit"),
                     to: param(:date, "Last day to include; omit for no upper limit") }.freeze

      tool "find_households", "Find households (families) by household name or a member's name, case-insensitive. " \
                              "Returns id, name, side, RSVP response and member names; at most 20.",
           name_query: param(:string, "Part of a household or guest name", required: true, max: 100)
      tool "household_details", "Full details of one household: response, dietary note, phone, members with phones, and travel plans.",
           household_id: param(:integer, "Household id from find_households", required: true, min: 1, max: 2**62)
      tool "headcount", "Live headcount: households attending, declined and pending, and people (adults, children, infants, by side) " \
                        "counted in attending households only."
      tool "arrivals", "Who arrives on which date and time, with transport details, for attending households only. Optional date range.",
           DATE_RANGE
      tool "departures", "Who leaves on which date and time, with transport details, for attending households only. Optional date range.",
           DATE_RANGE
      tool "events", "All events with start and end times, venue, address, dress code, whether guests can see them, and menus."
      tool "recent_changes", "Most recent changes: RSVP responses, member and travel edits, newest first.",
           limit: param(:integer, "How many to return (default 20)", min: 1, max: 50)

      def initialize(wedding:)
        @wedding = wedding
      end

      private

      def households = @wedding.households.kept

      def run_find_households(name_query:)
        like = "%#{::Household.sanitize_sql_like(name_query)}%"
        found = households
                .where("households.name ILIKE :q OR EXISTS (SELECT 1 FROM guests WHERE guests.household_id = households.id AND guests.name ILIKE :q)", q: like)
                .includes(:guests).order(:name, :id).limit(FIND_LIMIT + 1).to_a
        { households: found.first(FIND_LIMIT).map { |h| { id: h.id, name: h.name, side: h.side, response: h.response, members: h.guests.sort_by(&:id).map(&:name) } },
          truncated: found.size > FIND_LIMIT }
      end

      def run_household_details(household_id:)
        household = households.includes(:guests, :travel_plans).find_by(id: household_id) or raise Error, "household not found"
        { id: household.id, name: household.name, side: household.side, response: household.response,
          responded_at: local_time(household.responded_at, @wedding.time_zone), dietary_note: household.dietary_note.presence,
          phone: household.phone.presence, members: household.guests.sort_by(&:id).map { |g| member_json(g) },
          travel: travel_json(household) }
      end

      def run_headcount = Headcount.new(@wedding).call.to_h

      def run_arrivals(from: nil, to: nil) = schedule(:arrivals, from, to)

      def run_departures(from: nil, to: nil) = schedule(:departures, from, to)

      def schedule(kind, from, to)
        raise Error, "to must not be before from" if from && to && to < from

        rows = Travel::Schedule.new(@wedding).public_send(kind, from:, to:).map { |row| schedule_json(row) }
        capped(rows)
      end

      def schedule_json(row)
        { date: row.date.iso8601, time: clock(row.time), household: row.household.name, household_id: row.household.id,
          people: row.people, count: row.count, transport_mode: row.transport_mode,
          transport_number: row.transport_number.presence, station: row.station.presence, needs_parking: row.needs_parking }
      end

      def run_events
        events = @wedding.events.includes(:menu_items).limit(ROW_CAP + 1).to_a
        { events: events.first(ROW_CAP).map { |e| event_json(e, @wedding.time_zone, organizer: true) }, truncated: events.size > ROW_CAP }
      end

      def run_recent_changes(limit: 20)
        changes = RsvpChange.where(wedding_id: @wedding.id).includes(:household).order(id: :desc).limit(limit)
        { changes: changes.map { |change| change_json(change) } }
      end

      # A link rotation's old/new values are fragments of guest link tokens;
      # they never leave the app.
      def change_json(change)
        secret = change.kind == "token_regenerated"
        { when: local_time(change.created_at, @wedding.time_zone), household: change.household.name, kind: change.kind,
          actor: change.actor_label, old_value: secret ? nil : change.old_value, new_value: secret ? nil : change.new_value }
      end
    end
  end
end

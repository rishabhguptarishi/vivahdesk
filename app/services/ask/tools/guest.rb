module Ask
  module Tools
    # What a guest's Ask can look up. Neither tool takes an id: both read the
    # household of the guest link the engine was built for, so nothing the guest
    # types can point them at another household.
    class Guest < Base
      tool "my_household", "The asker's own household: RSVP response, dietary note, members (relation, age group, phone) and travel plans."
      tool "events", "The wedding's events that are open to guests, with times, venues, dress code and menus."

      def initialize(household:)
        @household_id = household.id
        @wedding_id = household.wedding_id
      end

      private

      # Re-read on every call so a household removed mid-conversation stops answering.
      def household
        ::Household.kept.includes(:guests, :travel_plans, :wedding).find_by(id: @household_id, wedding_id: @wedding_id)
      end

      def run_my_household
        home = household
        raise Error, "household not found" unless home && home.wedding.discarded_at.nil?

        { name: home.name, response: home.response, responded_at: local_time(home.responded_at, home.wedding.time_zone),
          dietary_note: home.dietary_note.presence, phone: home.phone.presence,
          members: home.guests.sort_by(&:id).map { |g| member_json(g) }, travel: travel_json(home) }
      end

      def run_events
        home = household
        raise Error, "household not found" unless home && home.wedding.discarded_at.nil?

        events = home.wedding.events.where(visible_to_guests: true).includes(:menu_items).limit(ROW_CAP + 1).to_a
        { events: events.first(ROW_CAP).map { |e| event_json(e, home.wedding.time_zone, organizer: false) }, truncated: events.size > ROW_CAP }
      end
    end
  end
end

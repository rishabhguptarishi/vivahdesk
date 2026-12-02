module Weddings
  # A wedding form with a new address. Future events still at the old address can
  # follow it, once the organizer confirms; see apply!.
  class AddressChange
    def initialize(wedding)
      @wedding = wedding
      @old_address = wedding.address_was.to_s.squish
      @changed = wedding.address_changed? && @old_address.present? && wedding.address.to_s.squish != @old_address
    end

    def matching_events
      @matching_events ||= @changed ? find_matching_events : []
    end

    # Saves the wedding and moves the matching events in one transaction, then
    # tells the families. Returns the updated events.
    def apply!(user)
      events = matching_events.to_a
      Wedding.transaction do
        @wedding.save!
        events.each { |event| event.update!(address: @wedding.address, place_id: @wedding.place_id, venue_name: nil) }
      end
      if events.any?(&:visible_to_guests)
        VenueChangeNoticeJob.perform_later(@wedding.id, events.map(&:id), user.id)
      end
      events
    end

    private

    def find_matching_events
      @wedding.events.where("starts_at > ?", Time.current)
              .where("regexp_replace(btrim(address), '\\s+', ' ', 'g') = ?", @old_address).to_a
    end
  end
end

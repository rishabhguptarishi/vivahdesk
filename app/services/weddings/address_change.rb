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
    # If another submit already changed the stored address, only the wedding is saved.
    def apply!(user)
      events = matching_events.to_a
      Wedding.transaction do
        # Not @wedding.lock!: that would reload and discard the assigned attributes.
        events = [] unless Wedding.lock.find(@wedding.id).address.to_s.squish == @old_address
        @wedding.save!
        events.each { |event| event.update!(address: @wedding.address, place_id: @wedding.place_id, venue_name: nil) }
      end
      if events.any?(&:visible_to_guests)
        VenueChangeNoticeJob.perform_later(@wedding.id, events.map(&:id), user.id, @wedding.address)
      end
      events
    end

    private

    def find_matching_events
      @wedding.events.where("starts_at > ?", Time.current).select { |event| event.address.to_s.squish == @old_address }
    end
  end
end

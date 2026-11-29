module Rsvps
  class NotInvited < StandardError; end

  # The single path for changing an RSVP answer, whether it comes from the
  # household link or from an organizer. Logs each real change.
  class Record
    GUEST_LINK_LABEL = "guest link".freeze

    def self.call(**) = new(**).call

    def initialize(guest:, event:, status:, source:, actor:)
      @guest = guest
      @event = event
      @status = status.to_s
      @source = source.to_s
      @label = self.class.actor_label(actor)
      raise ArgumentError, "unknown status: #{status}" unless Rsvp::STATUSES.include?(@status)
      raise ArgumentError, "unknown source: #{source}" unless Rsvp::SOURCES.include?(@source)
    end

    def self.actor_label(actor)
      case actor
      when User then actor.name.presence || actor.email
      when :guest_link then GUEST_LINK_LABEL
      else raise ArgumentError, "unknown actor: #{actor.inspect}"
      end
    end

    def call
      Rsvp.transaction do
        rsvp = Rsvp.find_by(guest_id: @guest.id, event_id: @event.id) or raise NotInvited
        rsvp.with_lock do
          next if rsvp.status == @status

          old = rsvp.status
          guest = Guest.includes(:household).find(rsvp.guest_id)
          rsvp.update!(status: @status, source: @source, responded_at: Time.current, last_changed_by: @label)
          RsvpChange.create!(wedding_id: guest.household.wedding_id, household_id: guest.household_id,
                             rsvp:, kind: "rsvp", actor_label: @label, old_value: old, new_value: @status)
        end
        rsvp
      end
    end
  end
end

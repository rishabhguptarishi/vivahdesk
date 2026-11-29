module Rsvps
  # Brings a household's RSVP rows in line with its guests x invited events:
  # inserts missing pending rows, removes rows for events no longer invited.
  # Never touches existing rows' answers. Idempotent.
  class Sync
    def self.call(household) = new(household).call

    def initialize(household)
      @household = household
    end

    def call
      return if @household.nil? || !Household.exists?(@household.id)

      Rsvp.transaction do
        remove_stale
        insert_missing
      end
    end

    private

    def guest_ids = @guest_ids ||= Guest.where(household_id: @household.id).pluck(:id)
    def event_ids = @event_ids ||= EventInvitation.where(household_id: @household.id).pluck(:event_id)

    def remove_stale
      Rsvp.where(guest_id: guest_ids).where.not(event_id: event_ids).delete_all
    end

    def insert_missing
      existing = Rsvp.where(guest_id: guest_ids, event_id: event_ids).pluck(:guest_id, :event_id).to_set
      now = Time.current
      rows = guest_ids.product(event_ids).reject { |pair| existing.include?(pair) }.map do |guest_id, event_id|
        { guest_id:, event_id:, status: "pending", created_at: now, updated_at: now }
      end
      Rsvp.insert_all(rows, unique_by: %i[guest_id event_id]) if rows.any?
    end
  end
end

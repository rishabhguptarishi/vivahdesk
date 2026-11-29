module Guests
  # Narrows a wedding's kept households by the guest-list query params. Values
  # that are not recognised are ignored, never errors.
  class Filter
    def initialize(wedding, params)
      @wedding = wedding
      @params = params
    end

    def call
      scope = @wedding.households.kept
      scope = scope.where(side: side) if side
      scope = scope.where(id: EventInvitation.where(event_id: event_id).select(:household_id)) if event_id
      scope = scope.where(id: status_households) if status
      scope = scope.where(id: Guest.where(meal_preference: meal).select(:household_id)) if meal
      scope = scope.where(link_shared_at: nil) if unshared?
      scope = search(scope) if query
      scope.order(:name, :id)
    end

    private

    def value(key) = @params[key].is_a?(String) ? @params[key].strip : nil

    def known(key, allowed) = value(key).presence_in(allowed)

    def side = known(:side, Household::SIDES)
    def status = known(:status, Rsvp::STATUSES)
    def meal = known(:meal, Guest::MEAL_PREFERENCES)
    def query = value(:q).presence
    def unshared? = %w[1 true].include?(value(:unshared))

    def event_id
      return @event_id if defined?(@event_id)

      id = Integer(value(:event_id).to_s, exception: false)
      @event_id = id if id && @wedding.events.exists?(id)
    end

    def status_households
      rsvps = Rsvp.where(status: status)
      rsvps = rsvps.where(event_id: event_id) if event_id
      Guest.where(id: rsvps.select(:guest_id)).select(:household_id)
    end

    def search(scope)
      like = "%#{ApplicationRecord.sanitize_sql_like(query)}%"
      scope.where("households.name ILIKE :like OR households.id IN (:guests)", like: like,
                  guests: Guest.where("guests.name ILIKE ?", like).select(:household_id))
    end
  end
end

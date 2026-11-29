module Guests
  # Narrows a wedding's kept households by the guest-list query params. Values
  # that are not recognised are ignored, never errors.
  class Filter
    KEYS = %w[response side arrival_on has_new unshared q].freeze

    def initialize(wedding, params)
      @wedding = wedding
      @params = params
    end

    def call
      scope = @wedding.households.kept
      scope = scope.where(response: response) if response
      scope = scope.where(side: side) if side
      scope = scope.where(id: TravelPlan.where(arrival_on: arrival_on).select(:household_id)) if arrival_on
      scope = scope.where(id: unreviewed_members.select(:household_id)) if has_new?
      scope = scope.where(link_shared_at: nil) if unshared?
      scope = search(scope) if query
      scope.order(:name, :id)
    end

    private

    def value(key) = @params[key].is_a?(String) ? @params[key].strip : nil

    def known(key, allowed) = value(key).presence_in(allowed)

    def response = known(:response, Household::RESPONSES)
    def side = known(:side, Household::SIDES)
    def query = value(:q).presence
    def unshared? = %w[1 true].include?(value(:unshared))
    def has_new? = %w[1 true].include?(value(:has_new))

    # A date in ISO form (yyyy-mm-dd); anything else is ignored.
    def arrival_on
      return @arrival_on if defined?(@arrival_on)

      @arrival_on = Date.iso8601(value(:arrival_on).to_s)
    rescue Date::Error
      @arrival_on = nil
    end

    # Members the family added that no organizer has looked at yet.
    def unreviewed_members = Guest.where(added_by_guest: true, reviewed_at: nil)

    def search(scope)
      like = "%#{ApplicationRecord.sanitize_sql_like(query)}%"
      scope.where("households.name ILIKE :like OR households.id IN (:guests)", like: like,
                  guests: Guest.where("guests.name ILIKE ?", like).select(:household_id))
    end
  end
end

# Finds the families a guest might belong to from the name they typed. Reveals
# only the family and its masked login numbers, never member names.
module Guests
  class FamilyLookup
    LIMIT = 3
    Match = Data.define(:household, :masked_numbers)

    def self.call(wedding:, name:) = new(wedding, name).call

    def initialize(wedding, name)
      @wedding = wedding
      @typed = name.to_s.squish.downcase
    end

    def call
      return [] if @typed.length < 2

      ranked = []
      @wedding.households.kept.includes(:guests).order(:id).each do |household|
        names = household.guests.map { |guest| guest.name.to_s.squish.downcase }
        if names.include?(@typed)
          ranked << [ 0, household ]
        elsif names.any? { |full| partial?(full) }
          ranked << [ 1, household ]
        end
      end
      ranked.sort_by { |rank, household| [ rank, household.id ] }.first(LIMIT).map do |_, household|
        Match.new(household:, masked_numbers: household.login_numbers.map { PhoneNumber.mask(_1) })
      end
    end

    private

    # Two or more typed words whose first and last are whole words of the member's name.
    def partial?(full)
      words = @typed.split
      return false if words.size < 2

      parts = full.split
      parts.include?(words.first) && parts.include?(words.last)
    end
  end
end

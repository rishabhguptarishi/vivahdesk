require "csv"

module Guests
  # One CSV row per guest, then a blank row and a meal summary of the people coming.
  # Every cell is guarded against spreadsheet formula injection.
  class CsvExport
    FORMULA_START = /\A[=+\-@\t\r]/
    MEALS = Headcount::MEALS

    def self.call(wedding, households) = new(wedding, households).call

    # Prefixes any text a spreadsheet would run as a formula.
    def self.guard(row) = row.map { |value| value.is_a?(String) && value.match?(FORMULA_START) ? "'#{value}" : value }

    def initialize(wedding, households)
      @wedding = wedding
      @households = households.to_a
    end

    def call
      preload
      CSV.generate do |csv|
        csv << safe(header)
        @households.each { |household| household_rows(household).each { |row| csv << safe(row) } }
        csv << []
        meal_summary.each { |row| csv << safe(row) }
      end
    end

    private

    def events = @events ||= @wedding.events.to_a

    def preload
      ActiveRecord::Associations::Preloader.new(
        records: @households, associations: [ :event_invitations, { guests: :rsvps } ]
      ).call
    end

    def header
      Guests::CsvImport::COLUMNS + events.map { |event| I18n.t("guests.export.rsvp_column", event: event.name) }
    end

    def household_rows(household)
      invited = household.event_invitations.map(&:event_id).to_set
      invited_names = events.select { |event| invited.include?(event.id) }.map(&:name).join(";")
      guests = household.guests.sort_by(&:id)
      guests = [ nil ] if guests.empty?
      guests.map do |guest|
        [ household.name, guest&.name, household.side, household.phone, guest&.age_group, guest&.meal_preference,
          invited_names, *events.map { |event| status(guest, event) } ]
      end
    end

    def status(guest, event)
      guest&.rsvps&.find { |rsvp| rsvp.event_id == event.id }&.status
    end

    # Meals of the people in attending households (infants included: they come too).
    def meal_summary
      counts = Guest.joins(:household).merge(@wedding.households.kept.where(response: "attending"))
                    .group(:meal_preference).count
      [ [ I18n.t("guests.export.meals_attending") ],
        *MEALS.map { |meal| [ I18n.t("guests.meals.#{meal}"), counts.fetch(meal == :unspecified ? nil : meal.to_s, 0) ] } ]
    end

    def safe(row) = self.class.guard(row)
  end
end

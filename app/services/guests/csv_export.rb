require "csv"

module Guests
  # One CSV row per member: who, the family's response and when and how they
  # travel (the member's own plan if they have one, else the family plan).
  # Every cell is guarded against spreadsheet formula injection.
  class CsvExport
    FORMULA_START = /\A[=+\-@\t\r]/
    COLUMNS = %w[household guest relation side phone age_group response main_contact arrival_on arrival_time
                 departure_on departure_time transport_mode transport_number station].freeze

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
        csv << safe(COLUMNS)
        @households.each { |household| household_rows(household).each { |row| csv << safe(row) } }
      end
    end

    private

    def preload
      ActiveRecord::Associations::Preloader.new(records: @households, associations: [ :travel_plans, :guests ]).call
    end

    def household_rows(household)
      family = household.travel_plans.find { |plan| plan.guest_id.nil? }
      own = household.travel_plans.select(&:guest_id).index_by(&:guest_id)
      members = household.guests.sort_by(&:id)
      members = [ nil ] if members.empty?
      members.map do |guest|
        [ household.name, guest&.name, guest&.relation, household.side, household.phone, guest&.age_group,
          household.response, guest ? (guest.main_contact? ? "yes" : "no") : nil, *travel_cells(own[guest&.id] || family) ]
      end
    end

    def travel_cells(plan)
      return Array.new(7) unless plan

      [ plan.arrival_on&.iso8601, plan.arrival_time&.strftime("%H:%M"), plan.departure_on&.iso8601, plan.departure_time&.strftime("%H:%M"),
        plan.transport_mode, plan.transport_number, plan.station ]
    end

    def safe(row) = self.class.guard(row)
  end
end

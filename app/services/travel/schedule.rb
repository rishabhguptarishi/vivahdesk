module Travel
  # Who arrives or leaves when, for pickups and rooms. Attending, kept
  # households only. One row per travel plan: the family plan covers the members
  # without a plan of their own that has a date; a member travelling separately
  # gets their own row. Three queries however many households there are.
  class Schedule
    Row = Data.define(:date, :time, :household, :people, :count, :transport_mode,
                      :transport_number, :station, :needs_parking)

    def initialize(wedding)
      @wedding = wedding
    end

    def arrivals(from: nil, to: nil) = rows(:arrival, from, to)

    def departures(from: nil, to: nil) = rows(:departure, from, to)

    private

    def rows(kind, from, to)
      date_attr = :"#{kind}_on"
      time_attr = :"#{kind}_time"
      result = households.flat_map { |household| household_rows(household, date_attr, time_attr) }
      result = result.select { |row| (from.nil? || row.date >= from) && (to.nil? || row.date <= to) }
      result.sort_by { |row| [ row.date, row.time ? 0 : 1, row.time&.seconds_since_midnight.to_f, row.household.name ] }
    end

    def households
      @wedding.households.kept.where(response: "attending").includes(:guests, :travel_plans)
    end

    def household_rows(household, date_attr, time_attr)
      members = household.guests.sort_by(&:id)
      plans = household.travel_plans
      own = plans.select { |plan| plan.guest_id && plan.public_send(date_attr) }.index_by(&:guest_id)
      family = plans.find { |plan| plan.guest_id.nil? && plan.public_send(date_attr) }
      rows = own.map { |guest_id, plan| build(plan, household, members.select { |m| m.id == guest_id }, date_attr, time_attr) }
      rest = members.reject { |m| own.key?(m.id) }
      rows << build(family, household, rest, date_attr, time_attr) if family && rest.any?
      rows
    end

    def build(plan, household, people, date_attr, time_attr)
      Row.new(date: plan.public_send(date_attr), time: plan.public_send(time_attr), household: household,
              people: people.map(&:name), count: people.size, transport_mode: plan.transport_mode,
              transport_number: plan.transport_number, station: plan.station, needs_parking: plan.needs_parking)
    end
  end
end

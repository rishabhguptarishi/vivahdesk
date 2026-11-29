# Live headcounts for a wedding, per event or overall. This is the only place
# the counting rules live (ruling R22):
#
# * Only kept households (discarded_at nil) count.
# * Per event: only households invited to that event, only their RSVP rows for it.
# * `attending` is catering plates: attending adults + children. Infants are
#   counted only in `infants`. `open_seats` is never added to `attending`.
# * Overall (event nil) counts distinct guests across all invited events.
# * Households with no guests count in none of the household numbers.
#
# Both modes share one per-guest aggregation, so the rules cannot drift apart:
# per event each guest has exactly one row; overall a guest has one per invite.
# Three grouped queries run regardless of how many households there are.
class Headcount
  SIDES = %i[bride groom both].freeze
  MEALS = %i[veg non_veg jain no_onion_garlic other unspecified].freeze

  Result = Data.define(:attending, :adults, :children, :infants, :pending, :declined,
                       :open_seats, :by_side, :meals,
                       :households_invited, :households_responded, :households_partial)

  def initialize(wedding)
    @wedding = wedding
  end

  def for(event = nil)
    @event = event
    guests = guest_totals
    households = household_totals
    Result.new(
      attending: attending(guests), adults: age_total(guests, "adult"),
      children: age_total(guests, "child"), infants: age_total(guests, "infant"),
      pending: guests.sum { |r| r["pending"] }, declined: guests.sum { |r| r["declined"] },
      open_seats: open_seats,
      by_side: by_side(guests), meals: meals(guests),
      households_invited: households["invited"],
      households_responded: households["responded"],
      households_partial: households["partial"]
    )
  end

  private

  # One row per guest: how many invited-event rows they have and in which status.
  def per_guest_sql
    event_filter = @event ? "AND r.event_id = :event_id" : ""
    <<~SQL.squish
      SELECT g.id AS guest_id, g.household_id, g.age_group, g.meal_preference, h.side,
             COUNT(*) AS rows_total,
             COUNT(*) FILTER (WHERE r.status = 'attending') AS rows_attending,
             COUNT(*) FILTER (WHERE r.status = 'pending')   AS rows_pending,
             COUNT(*) FILTER (WHERE r.status = 'declined')  AS rows_declined
      FROM rsvps r
      JOIN guests g ON g.id = r.guest_id
      JOIN households h ON h.id = g.household_id
      JOIN event_invitations ei ON ei.household_id = h.id AND ei.event_id = r.event_id
      WHERE h.wedding_id = :wedding_id AND h.discarded_at IS NULL #{event_filter}
      GROUP BY g.id, h.side
    SQL
  end

  def select_rows(sql)
    binds = { wedding_id: @wedding.id, event_id: @event&.id }
    ApplicationRecord.connection.select_all(ApplicationRecord.sanitize_sql_array([ sql, binds ])).to_a
  end

  # Distinct-guest totals grouped by age group, side and meal preference.
  def guest_totals
    select_rows(<<~SQL.squish)
      WITH per_guest AS (#{per_guest_sql})
      SELECT age_group, side, meal_preference,
             COUNT(*) FILTER (WHERE rows_attending > 0) AS attending,
             COUNT(*) FILTER (WHERE rows_pending > 0)   AS pending,
             COUNT(*) FILTER (WHERE rows_declined = rows_total) AS declined
      FROM per_guest
      GROUP BY age_group, side, meal_preference
    SQL
  end

  def household_totals
    select_rows(<<~SQL.squish).first
      WITH per_guest AS (#{per_guest_sql}),
      per_household AS (
        SELECT household_id, SUM(rows_total)::bigint AS rows_total, SUM(rows_pending)::bigint AS rows_pending
        FROM per_guest GROUP BY household_id
      )
      SELECT COUNT(*) AS invited,
             COUNT(*) FILTER (WHERE rows_pending = 0) AS responded,
             COUNT(*) FILTER (WHERE rows_pending > 0 AND rows_pending < rows_total) AS partial
      FROM per_household
    SQL
  end

  # Seats still unclaimed in invited households, empty households included.
  def open_seats
    event_filter = @event ? "AND ei.event_id = :event_id" : ""
    select_rows(<<~SQL.squish).first["open_seats"]
      SELECT COALESCE(SUM(GREATEST(h.seats_allowed - (SELECT COUNT(*) FROM guests g WHERE g.household_id = h.id), 0)), 0)::bigint AS open_seats
      FROM households h
      WHERE h.wedding_id = :wedding_id AND h.discarded_at IS NULL
        AND EXISTS (SELECT 1 FROM event_invitations ei WHERE ei.household_id = h.id #{event_filter})
    SQL
  end

  def plate_rows(guests) = guests.reject { |r| r["age_group"] == "infant" }

  def attending(guests) = plate_rows(guests).sum { |r| r["attending"] }

  def age_total(guests, age_group)
    guests.select { |r| r["age_group"] == age_group }.sum { |r| r["attending"] }
  end

  def by_side(guests)
    totals = SIDES.index_with(0)
    plate_rows(guests).each { |r| totals[r["side"].to_sym] += r["attending"] }
    totals
  end

  def meals(guests)
    totals = MEALS.index_with(0)
    plate_rows(guests).each { |r| totals[(r["meal_preference"] || "unspecified").to_sym] += r["attending"] }
    totals
  end
end

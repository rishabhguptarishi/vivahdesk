# Live headcount for a wedding: the only place the counting rules live.
#
# * Only kept households (discarded_at nil) count.
# * People are counted only in attending households; declined and pending
#   households add to their household counts but never to people.
# * `new_members` are family-added members an organizer has not reviewed yet,
#   in attending households.
# Three grouped queries run regardless of how many households there are.
class Headcount
  SIDES = %i[bride groom both].freeze
  MEALS = %i[veg non_veg jain no_onion_garlic other unspecified].freeze

  Result = Data.define(:households_attending, :households_declined, :households_pending,
                       :people, :adults, :children, :infants, :by_side, :new_members)

  def initialize(wedding)
    @wedding = wedding
  end

  def call
    responses = households.group(:response).count
    people = attending_members.group("households.side", "guests.age_group").count
    Result.new(
      households_attending: responses.fetch("attending", 0),
      households_declined: responses.fetch("declined", 0),
      households_pending: responses.fetch("pending", 0),
      people: people.values.sum,
      adults: age_total(people, "adult"), children: age_total(people, "child"), infants: age_total(people, "infant"),
      by_side: SIDES.index_with { |side| people.sum { |(s, _), n| s == side.to_s ? n : 0 } },
      new_members: attending_members.where(added_by_guest: true, reviewed_at: nil).count
    )
  end

  private

  def households = @wedding.households.kept

  def attending_members
    Guest.joins(:household).merge(households.where(response: "attending"))
  end

  def age_total(people, age_group) = people.sum { |(_, age), n| age == age_group ? n : 0 }
end

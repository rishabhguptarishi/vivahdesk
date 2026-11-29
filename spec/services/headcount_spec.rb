require "rails_helper"

RSpec.describe Headcount do
  let(:wedding) { create(:wedding) }
  let!(:event_a) { create(:event, wedding: wedding, name: "Sangeet") }
  let!(:event_b) { create(:event, wedding: wedding, name: "Reception") }

  def household(side:, seats:, events:)
    create(:household, wedding: wedding, side: side, seats_allowed: seats).tap do |h|
      events.each { |e| create(:event_invitation, household: h, event: e) }
    end
  end

  def guest(household, age_group: "adult", meal: nil)
    create(:guest, household: household, age_group: age_group, meal_preference: meal)
  end

  def answer(guest, event, status)
    Rsvp.find_by!(guest: guest, event: event).update!(status: status)
  end

  def query_count
    count = 0
    counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
    count
  end

  # h1 bride: fully answered, invited A+B.   h2 groom: partial, invited A only.
  # h3 both: adult + infant, invited A+B.    h4 bride: no guests, invited A.
  let!(:h1) { household(side: "bride", seats: 4, events: [ event_a, event_b ]) }
  let!(:h2) { household(side: "groom", seats: 3, events: [ event_a ]) }
  let!(:h3) { household(side: "both", seats: 2, events: [ event_a, event_b ]) }
  let!(:h4) { household(side: "bride", seats: 5, events: [ event_a ]) }

  before do
    h1_adult = guest(h1, meal: "veg")
    h1_child = guest(h1, age_group: "child", meal: "jain")
    answer(h1_adult, event_a, "attending")
    answer(h1_adult, event_b, "attending")
    answer(h1_child, event_a, "attending")
    answer(h1_child, event_b, "declined")

    h2_answered = guest(h2, meal: "non_veg")
    answer(h2_answered, event_a, "attending")
    guest(h2) # added after the household answered: pending

    h3_adult = guest(h3, meal: "other")
    h3_infant = guest(h3, age_group: "infant")
    answer(h3_adult, event_a, "attending")
    answer(h3_adult, event_b, "declined")
    answer(h3_infant, event_a, "attending")
    answer(h3_infant, event_b, "declined")
  end

  it "counts event A exactly" do
    result = described_class.new(wedding).for(event_a)
    expect(result.to_h).to eq(
      attending: 4, adults: 3, children: 1, infants: 1, pending: 1, declined: 0, open_seats: 8,
      by_side: { bride: 2, groom: 1, both: 1 },
      meals: { veg: 1, non_veg: 1, jain: 1, no_onion_garlic: 0, other: 1, unspecified: 0 },
      households_invited: 3, households_responded: 2, households_partial: 1
    )
  end

  it "counts event B exactly, ignoring households not invited to it" do
    result = described_class.new(wedding).for(event_b)
    expect(result.to_h).to eq(
      attending: 1, adults: 1, children: 0, infants: 0, pending: 0, declined: 3, open_seats: 2,
      by_side: { bride: 1, groom: 0, both: 0 },
      meals: { veg: 1, non_veg: 0, jain: 0, no_onion_garlic: 0, other: 0, unspecified: 0 },
      households_invited: 2, households_responded: 2, households_partial: 0
    )
  end

  it "counts overall by distinct guest" do
    result = described_class.new(wedding).for(nil)
    expect(result.to_h).to eq(
      attending: 4, adults: 3, children: 1, infants: 1, pending: 1, declined: 0, open_seats: 8,
      by_side: { bride: 2, groom: 1, both: 1 },
      meals: { veg: 1, non_veg: 1, jain: 1, no_onion_garlic: 0, other: 1, unspecified: 0 },
      households_invited: 3, households_responded: 2, households_partial: 1
    )
  end

  it "defaults to overall" do
    expect(described_class.new(wedding).for).to eq(described_class.new(wedding).for(nil))
  end

  it "counts a guest attending one event and declining another as attending, not declined, overall" do
    result = described_class.new(wedding).for(nil)
    expect(result.attending).to eq(4)
    expect(result.declined).to eq(0)
  end

  it "counts a guest who declined every event as declined overall" do
    g = guest(h1)
    answer(g, event_a, "declined")
    answer(g, event_b, "declined")
    result = described_class.new(wedding).for(nil)
    expect(result.declined).to eq(1)
    expect(result.attending).to eq(4)
  end

  it "puts guests without a meal preference under unspecified" do
    g = guest(h4)
    answer(g, event_a, "attending")
    result = described_class.new(wedding).for(event_a)
    expect(result.meals[:unspecified]).to eq(1)
    expect(result.attending).to eq(5)
    expect(result.open_seats).to eq(7)
  end

  it "ignores discarded households everywhere" do
    h1.update!(discarded_at: Time.current)
    a = described_class.new(wedding).for(event_a)
    expect(a.to_h).to eq(
      attending: 2, adults: 2, children: 0, infants: 1, pending: 1, declined: 0, open_seats: 6,
      by_side: { bride: 0, groom: 1, both: 1 },
      meals: { veg: 0, non_veg: 1, jain: 0, no_onion_garlic: 0, other: 1, unspecified: 0 },
      households_invited: 2, households_responded: 1, households_partial: 1
    )
    expect(described_class.new(wedding).for(nil).attending).to eq(2)
  end

  it "ignores other weddings" do
    other = create(:wedding)
    oe = create(:event, wedding: other)
    oh = create(:household, wedding: other)
    create(:event_invitation, household: oh, event: oe)
    create(:guest, household: oh)
    expect(described_class.new(wedding).for(event_a)).to have_attributes(attending: 4, pending: 1, households_invited: 3)
    expect(described_class.new(wedding).for(nil).pending).to eq(1)
  end

  it "returns zeros for a wedding with nothing in it" do
    empty = create(:wedding)
    event = create(:event, wedding: empty)
    [ event, nil ].each do |e|
      result = described_class.new(empty).for(e)
      expect(result.to_h.except(:by_side, :meals).values.uniq).to eq([ 0 ])
      expect(result.by_side).to eq(bride: 0, groom: 0, both: 0)
    end
  end

  describe "query count" do
    def build_households(count)
      count.times do
        h = household(side: "bride", seats: 3, events: [ event_a, event_b ])
        answer(guest(h, meal: "veg"), event_a, "attending")
        guest(h, age_group: "child")
      end
    end

    [ :event_a, nil ].each do |which|
      it "does not grow with the number of households (#{which.inspect})" do
        service = -> { described_class.new(wedding).for(which && send(which)) }
        build_households(3)
        small = query_count { service.call }
        build_households(7)
        large = query_count { service.call }
        expect(large).to eq(small)
        expect(small).to be <= 4
      end
    end
  end
end

require "rails_helper"

RSpec.describe TravelPlan do
  it "is valid with a family plan" do
    expect(build(:travel_plan)).to be_valid
  end

  it "rejects a departure before the arrival" do
    plan = build(:travel_plan, arrival_on: Date.new(2027, 2, 12), departure_on: Date.new(2027, 2, 11))
    expect(plan).not_to be_valid
    expect(plan.errors[:departure_on]).to be_present
  end

  it "allows a same-day departure and a plan with only one date" do
    expect(build(:travel_plan, arrival_on: Date.new(2027, 2, 12), departure_on: Date.new(2027, 2, 12))).to be_valid
    expect(build(:travel_plan, arrival_on: nil)).to be_valid
  end

  it "rejects an unknown transport mode" do
    expect(build(:travel_plan, transport_mode: "rocket")).not_to be_valid
  end

  it "rejects a member plan whose guest is in another household" do
    guest = create(:guest)
    plan = build(:travel_plan, household: create(:household), guest:)
    expect(plan).not_to be_valid
    expect(plan.errors[:guest]).to be_present
  end

  it "accepts a member plan for a guest of the household" do
    household = create(:household)
    guest = create(:guest, household:)
    expect(build(:travel_plan, household:, guest:)).to be_valid
  end

  it "allows only one family plan per household" do
    household = create(:household)
    create(:travel_plan, household:)
    expect(build(:travel_plan, household:)).not_to be_valid
    expect { build(:travel_plan, household:).save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "allows only one plan per guest" do
    household = create(:household)
    guest = create(:guest, household:)
    create(:travel_plan, household:, guest:)
    expect(build(:travel_plan, household:, guest:)).not_to be_valid
  end

  it "is reachable from the household and the guest" do
    household = create(:household)
    guest = create(:guest, household:)
    family = create(:travel_plan, household:)
    own = create(:travel_plan, household:, guest:)
    expect(household.family_travel_plan).to eq(family)
    expect(guest.travel_plan).to eq(own)
  end
end

RSpec.describe TravelPlan, "date window" do
  let(:wedding) { create(:wedding, starts_on: Date.new(2027, 2, 12), ends_on: Date.new(2027, 2, 14)) }
  let(:household) { create(:household, wedding:) }

  it "rejects an outlier arrival or departure date" do
    plan = build(:travel_plan, household:, arrival_on: Date.new(1, 1, 1), departure_on: Date.new(9999, 12, 31))
    expect(plan).not_to be_valid
    expect(plan.errors[:arrival_on]).to be_present
    expect(plan.errors[:departure_on]).to be_present
  end

  it "accepts dates up to 60 days either side of the wedding" do
    expect(build(:travel_plan, household:, arrival_on: Date.new(2027, 2, 12) - 60, departure_on: Date.new(2027, 2, 14) + 60)).to be_valid
    expect(build(:travel_plan, household:, arrival_on: Date.new(2027, 2, 12) - 61, departure_on: nil)).not_to be_valid
  end

  it "uses today minus a year to plus three years without wedding dates" do
    household.wedding.starts_on = nil
    household.wedding.ends_on = nil
    expect(build(:travel_plan, household:, arrival_on: Date.current + 2.years, departure_on: nil)).to be_valid
    expect(build(:travel_plan, household:, arrival_on: Date.current + 4.years, departure_on: nil)).not_to be_valid
  end
end

RSpec.describe TravelPlan, "stored out-of-window dates" do
  let(:wedding) { create(:wedding, starts_on: Date.new(2027, 2, 12), ends_on: Date.new(2027, 2, 14)) }
  let(:household) { create(:household, wedding:) }

  it "still saves when an unrelated field changes, but not when the date changes to another bad one" do
    plan = build(:travel_plan, household:, arrival_on: Date.new(2027, 2, 12), departure_on: nil)
    plan.save!
    wedding.update_columns(starts_on: Date.new(2027, 6, 1), ends_on: Date.new(2027, 6, 3))
    plan = TravelPlan.find(plan.id)
    expect(plan.update(station: "Pune")).to be(true)
    expect(plan.update(arrival_on: Date.new(2027, 2, 13))).to be(false)
  end
end

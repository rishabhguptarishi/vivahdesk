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

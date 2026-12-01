require "rails_helper"

RSpec.describe Household do
  it "has a pending response, reminders on and no responded_at by default" do
    household = create(:household)
    expect(household).to be_response_pending
    expect(household.whatsapp_reminders).to be(true)
    expect(household.responded_at).to be_nil
  end

  it "has prefixed response predicates" do
    expect(build(:household, response: "attending")).to be_response_attending
    expect(build(:household, response: "declined")).to be_response_declined
    expect(build(:household, response: "maybe")).not_to be_valid
  end

  it "limits the dietary note to 500 characters" do
    expect(build(:household, dietary_note: "a" * 501)).not_to be_valid
    expect(build(:household, dietary_note: "a" * 500)).to be_valid
  end

  it "defaults locale to the wedding's default locale" do
    wedding = create(:wedding, default_locale: "hi")
    expect(create(:household, wedding:).locale).to eq("hi")
  end

  it "requires a name and a valid side" do
    expect(build(:household, name: "")).not_to be_valid
    expect(build(:household, side: "x")).not_to be_valid
  end

  it "lets a wedding with events, guests and travel plans be destroyed" do
    household = create(:household)
    create(:event, wedding: household.wedding)
    create(:travel_plan, household:, guest: create(:guest, household:))
    expect { household.wedding.destroy! }.not_to raise_error
    expect([ described_class, Guest, TravelPlan ].map(&:count)).to eq([ 0, 0, 0 ])
  end

  it "has a kept scope" do
    kept = create(:household)
    create(:household, discarded_at: Time.current)
    expect(described_class.kept).to contain_exactly(kept)
  end

  it "destroys guests and travel plans with it" do
    household = create(:household)
    create(:travel_plan, household:, guest: create(:guest, household:))
    expect { household.destroy! }.to change(TravelPlan, :count).by(-1).and change(Guest, :count).by(-1)
  end
end

RSpec.describe Guest do
  it "requires a name and valid enums" do
    expect(build(:guest, name: "")).not_to be_valid
    expect(build(:guest, age_group: "x")).not_to be_valid
  end
end

RSpec.describe Household, "phone" do
  let(:household) { create(:household, phone: "98765 43210") }

  it "normalizes the phone before validation" do
    expect(household.phone).to eq("+919876543210")
  end

  it "rejects a present but unparseable phone" do
    household = build(:household, phone: "12")
    expect(household).not_to be_valid
    expect(household.errors[:phone]).to include("is not a valid phone number")
  end

  it "allows a blank phone" do
    expect(build(:household, phone: " ")).to be_valid
    expect(create(:household, phone: " ").phone).to be_nil
  end

  it "has no per-family link columns" do
    expect(described_class.column_names).not_to include("token", "link_shared_at")
  end
end

RSpec.describe Guest, "phone" do
  it "normalizes and validates the phone" do
    expect(create(:guest, phone: "98765 43210").phone).to eq("+919876543210")
    guest = build(:guest, phone: "12")
    expect(guest).not_to be_valid
    expect(guest.errors[:phone]).to include("is not a valid phone number")
  end
end

RSpec.describe Household, "login numbers" do
  it "lists member phones as login numbers and finds households by phone" do
    household = create(:household)
    create(:guest, household:, phone: "+919876543210")
    create(:guest, household:, phone: nil)
    expect(household.login_numbers).to eq([ "+919876543210" ])
    expect(household.wedding.households_for_phone("+919876543210")).to eq([ household ])
    household.discard!
    expect(household.wedding.households_for_phone("+919876543210")).to be_empty
  end
end

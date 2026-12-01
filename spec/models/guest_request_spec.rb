require "rails_helper"

RSpec.describe GuestRequest do
  let(:wedding) { create(:wedding) }

  it "allows one pending request per number per wedding" do
    create(:guest_request, phone: "+919811111222", wedding:)
    expect(build(:guest_request, phone: "9811111222", wedding:)).not_to be_valid
    create(:guest_request, phone: "+919811111222", wedding: create(:wedding))
  end

  it "allows a new request after the earlier one was decided" do
    create(:guest_request, phone: "+919811111222", wedding:, status: "declined")
    expect(build(:guest_request, phone: "+919811111222", wedding:)).to be_valid
  end

  it "needs a household of this wedding for a number change, and none for a join" do
    mine = create(:household, wedding:)
    other = create(:household)
    expect(build(:guest_request, wedding:, kind: "number_change", household: nil)).not_to be_valid
    expect(build(:guest_request, wedding:, kind: "number_change", household: other)).not_to be_valid
    expect(build(:guest_request, wedding:, kind: "number_change", household: mine)).to be_valid
    expect(build(:guest_request, wedding:, kind: "join", household: mine)).not_to be_valid
  end

  it "rejects a discarded household, a blank or long name and a long note" do
    gone = create(:household, wedding:, discarded_at: Time.current)
    expect(build(:guest_request, wedding:, kind: "number_change", household: gone)).not_to be_valid
    expect(build(:guest_request, wedding:, name: " ")).not_to be_valid
    expect(build(:guest_request, wedding:, name: "a" * 101)).not_to be_valid
    expect(build(:guest_request, wedding:, note: "a" * 301)).not_to be_valid
  end

  it "can still be decided after its family is destroyed or discarded" do
    gone = create(:household, wedding:)
    request = create(:guest_request, wedding:, kind: "number_change", household: gone)
    gone.destroy!
    expect(request.reload.update(status: "declined")).to be(true)

    kept = create(:household, wedding:)
    other = create(:guest_request, wedding:, kind: "number_change", household: kept)
    kept.discard!
    expect(other.reload.update(status: "declined")).to be(true)
  end

  it "finds the latest request for a number" do
    old = create(:guest_request, wedding:, phone: "+919811111222", status: "declined")
    newer = create(:guest_request, wedding:, phone: "+919811111222")
    expect(described_class.latest_for(wedding:, phone: "+919811111222")).to eq(newer)
    expect(old).to be_declined
  end

  it "leaves requests behind when a family is destroyed" do
    household = create(:household, wedding:)
    request = create(:guest_request, wedding:, kind: "number_change", household:)
    household.destroy!
    expect(request.reload.household_id).to be_nil
  end
end

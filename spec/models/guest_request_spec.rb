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

  describe "#approve!" do
    let(:owner) { create(:user) }
    let(:household) { create(:household, wedding:) }
    let!(:sita) { create(:guest, household:, name: "Sita") }

    it "puts a number-change number on the chosen member" do
      request = create(:guest_request, wedding:, kind: "number_change", household:, phone: "+919811111222", name: "Sita")
      request.approve!(by: owner, guest_id: sita.id)
      expect(sita.reload.phone).to eq("+919811111222")
      expect(request.reload).to have_attributes(status: "approved", decided_by: owner)
      expect(household.rsvp_changes.last.kind).to eq("request_approved")
    end

    it "records the masked old number when it replaces one" do
      sita.update!(phone: "+919876500321")
      request = create(:guest_request, wedding:, kind: "number_change", household:, phone: "+919811111222", name: "Sita")
      request.approve!(by: owner, guest_id: sita.id)
      expect(household.rsvp_changes.find_by!(kind: "request_approved")).to have_attributes(
        old_value: "+91 98•••••321", new_value: "Sita: +91 98•••••222")
    end

    it "leaves old_value empty when the member had no number" do
      request = create(:guest_request, wedding:, kind: "number_change", household:, phone: "+919811111222", name: "Sita")
      request.approve!(by: owner, guest_id: sita.id)
      expect(household.rsvp_changes.find_by!(kind: "request_approved").old_value).to be_nil
    end

    it "adds a new member for a number change without a chosen member" do
      request = create(:guest_request, wedding:, kind: "number_change", household:, phone: "+919811111222", name: "Gita")
      guest = request.approve!(by: owner)
      expect(guest).to have_attributes(name: "Gita", phone: "+919811111222", household:)
      expect(guest.reviewed_at).to be_present
    end

    it "refuses a member of another family" do
      stranger = create(:guest, household: create(:household, wedding:))
      request = create(:guest_request, wedding:, kind: "number_change", household:, phone: "+919811111222")
      expect { request.approve!(by: owner, guest_id: stranger.id) }.to raise_error(ActiveRecord::RecordNotFound)
      expect(request.reload).to be_pending
    end

    it "fails cleanly when the family is gone" do
      request = create(:guest_request, wedding:, kind: "number_change", household:, phone: "+919811111222")
      household.destroy!
      expect { request.reload.approve!(by: owner) }.to raise_error(GuestRequest::NotApprovable)
      expect(request.reload).to be_pending
    end

    it "creates a new family for a join" do
      request = create(:guest_request, wedding:, kind: "join", phone: "+919811111333", name: "Ravi")
      guest = request.approve!(by: owner)
      expect(guest.household).to have_attributes(name: "Ravi", wedding:, side: "both")
      expect(guest).to have_attributes(phone: "+919811111333", main_contact: true)
    end

    it "joins an existing kept family" do
      request = create(:guest_request, wedding:, kind: "join", phone: "+919811111333", name: "Ravi")
      expect(request.approve!(by: owner, household_id: household.id).household).to eq(household)
    end

    it "refuses another wedding's family for a join" do
      request = create(:guest_request, wedding:, kind: "join", phone: "+919811111333", name: "Ravi")
      expect { request.approve!(by: owner, household_id: create(:household).id) }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it "fails when the number was taken meanwhile" do
      create(:guest, household: create(:household, wedding:), phone: "+919811111333")
      request = create(:guest_request, wedding:, kind: "join", phone: "+919811111333", name: "Ravi")
      expect { request.approve!(by: owner) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(request.reload.status).to eq("pending")
      expect(Household.where(wedding:, name: "Ravi")).to be_empty
    end

    it "cannot be decided twice" do
      request = create(:guest_request, wedding:, kind: "join", phone: "+919811111333", name: "Ravi")
      request.approve!(by: owner)
      expect { request.approve!(by: owner) }.to raise_error(GuestRequest::NotPending)
    end
  end

  describe "#decline!" do
    it "declines and logs on the family" do
      household = create(:household, wedding:)
      request = create(:guest_request, wedding:, kind: "number_change", household:)
      request.decline!(by: create(:user))
      expect(request.reload).to be_declined
      expect(household.rsvp_changes.last.kind).to eq("request_declined")
    end

    it "declines a join without logging" do
      request = create(:guest_request, wedding:)
      expect { request.decline!(by: create(:user)) }.not_to change(RsvpChange, :count)
      expect(request.reload).to be_declined
    end
  end
end

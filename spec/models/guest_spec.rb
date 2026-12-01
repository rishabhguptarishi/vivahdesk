require "rails_helper"

RSpec.describe Guest do
  it "makes the first guest of a household the main contact, not the second" do
    household = create(:household)
    first = create(:guest, household:)
    second = create(:guest, household:)
    expect(first.reload.main_contact).to be(true)
    expect(second.reload.main_contact).to be(false)
    expect(household.main_contact).to eq(first)
  end

  it "rejects a second main contact in the household" do
    household = create(:household)
    create(:guest, household:)
    other = build(:guest, household:, main_contact: true)
    expect(other).not_to be_valid
    expect(other.errors[:main_contact]).to be_present
    expect { other.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "treats organizer-added guests as reviewed and guest-added ones as reviewed only once stamped" do
    expect(build(:guest)).to be_reviewed
    added = build(:guest, added_by_guest: true)
    expect(added).not_to be_reviewed
    added.reviewed_at = Time.current
    expect(added).to be_reviewed
  end

  it "limits the relation to 50 characters" do
    expect(build(:guest, relation: "a" * 51)).not_to be_valid
    expect(build(:guest, relation: "a" * 50)).to be_valid
  end

  describe "login number uniqueness" do
    let(:wedding) { create(:wedding) }
    let!(:raj) { create(:guest, household: create(:household, wedding:, name: "Sharma"), name: "Raj", phone: "+919876543210") }

    it "rejects the same number on another family in the wedding" do
      guest = build(:guest, household: create(:household, wedding:), phone: "98765 43210")
      expect(guest).not_to be_valid
      expect(guest.errors.details[:phone]).to include(a_hash_including(error: :taken_in_wedding, name: "Raj", family: "Sharma"))
    end

    it "lets members of the same family share a number while another family still can't" do
      expect(build(:guest, household: raj.household, phone: "+919876543210")).to be_valid
      expect(build(:guest, household: create(:household, wedding:), phone: "+919876543210")).not_to be_valid
    end

    it "allows it in another wedding and ignores unchanged old duplicates" do
      expect(build(:guest, phone: "+919876543210")).to be_valid
      dup = build(:guest, household: create(:household, wedding:), phone: "+919876543210")
      dup.save!(validate: false)
      expect(dup.reload.update(name: "Renamed")).to be(true)
    end
  end
end

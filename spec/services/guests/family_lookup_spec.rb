require "rails_helper"

RSpec.describe Guests::FamilyLookup do
  let(:wedding) { create(:wedding) }
  let!(:sharma) { create(:household, wedding:, name: "Sharma family") }

  before do
    create(:guest, household: sharma, name: "Raj  Kumar Sharma", phone: "+919876543210")
    create(:guest, household: sharma, name: "Aarav Sharma")
  end

  it "matches a full name or first and last name, and masks numbers" do
    [ "aarav sharma", "Raj Sharma", " RAJ KUMAR SHARMA " ].each do |typed|
      expect(described_class.call(wedding:, name: typed).map(&:household)).to eq([ sharma ])
    end
    expect(described_class.call(wedding:, name: "Raj Sharma").first.masked_numbers).to eq([ "+91 98•••••210" ])
  end

  it "needs two words for a partial match and returns at most 3 families" do
    expect(described_class.call(wedding:, name: "Sharma")).to be_empty
    4.times { create(:guest, household: create(:household, wedding:), name: "Ravi Sharma") }
    expect(described_class.call(wedding:, name: "Ravi Sharma").size).to eq(3)
  end

  it "lists exact matches first" do
    partial = create(:household, wedding:, name: "Early")
    create(:guest, household: partial, name: "Aarav Kumar Sharma")
    exact = create(:household, wedding:, name: "Late")
    create(:guest, household: exact, name: "Aarav Sharma")
    expect(described_class.call(wedding:, name: "Aarav Sharma").map(&:household)).to eq([ sharma, exact, partial ])
  end

  it "ignores discarded families, other weddings and very short names" do
    sharma.update!(discarded_at: Time.current)
    other = create(:household)
    create(:guest, household: other, name: "Aarav Sharma")
    expect(described_class.call(wedding:, name: "Aarav Sharma")).to be_empty
    expect(described_class.call(wedding:, name: "A")).to be_empty
    expect(described_class.call(wedding:, name: nil)).to be_empty
  end
end

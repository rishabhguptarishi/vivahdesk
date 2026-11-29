require "rails_helper"

RSpec.describe Guests::QuickAdd do
  let(:wedding) { create(:wedding) }

  it "creates one household per blank-line group" do
    count = described_class.call(wedding, "Sharma family\nRaj\nSita\n\nVerma\nAmit", side: "groom")

    expect(count).to eq(2)
    sharma = wedding.households.find_by!(name: "Sharma family")
    expect(sharma.guests.order(:id).pluck(:name)).to eq(%w[Raj Sita])
    expect(sharma.side).to eq("groom")
    expect(sharma.response).to eq("pending")
    expect(sharma.guests.order(:id).map(&:main_contact)).to eq([ true, false ])
    expect(sharma.guests).to all(have_attributes(added_by_guest: false))
    expect(sharma.guests.map(&:reviewed?)).to eq([ true, true ])
    verma = wedding.households.find_by!(name: "Verma")
    expect(verma.guests.pluck(:name, :main_contact)).to eq([ [ "Amit", true ] ])
  end

  it "names a one-line group's household after its one guest" do
    described_class.call(wedding, "Priya Mehta", side: "bride")
    household = wedding.households.find_by!(name: "Priya Mehta")
    expect(household.guests.pluck(:name, :main_contact)).to eq([ [ "Priya Mehta", true ] ])
  end

  it "tolerates CRLF, extra blank lines and surrounding spaces" do
    count = described_class.call(wedding, "\r\n  A  \r\n B \r\n\r\n\r\n\r\nC\r\n", side: "both")
    expect(count).to eq(2)
    expect(wedding.households.find_by!(name: "A").guests.pluck(:name)).to eq([ "B" ])
  end

  it "falls back to both for an unknown side and creates nothing for blank text" do
    described_class.call(wedding, "Solo", side: "nonsense")
    expect(wedding.households.first.side).to eq("both")
    expect(described_class.call(wedding, " \n\n ", side: "bride")).to eq(0)
  end
end

require "rails_helper"
require "csv"

RSpec.describe Guests::CsvExport do
  let(:wedding) { create(:wedding) }

  def export(households = wedding.households) = CSV.parse(described_class.call(wedding, households))

  let(:header) do
    %w[household guest relation side phone age_group response main_contact arrival_on arrival_time departure_on departure_time
       transport_mode transport_number station]
  end

  it "writes one row per member with the response and the family travel" do
    household = create(:household, wedding: wedding, name: "Sharma", side: "bride", phone: "9876543210", response: "attending")
    create(:travel_plan, household: household, arrival_on: Date.new(2027, 2, 10), arrival_time: "14:30", departure_on: Date.new(2027, 2, 15),
                         transport_mode: "train", transport_number: "12951", station: "Pune")
    create(:guest, household: household, name: "Raj", relation: "Father")
    create(:guest, household: household, name: "Sita", age_group: "child")

    rows = export
    expect(rows[0]).to eq(header)
    expect(rows[1]).to eq([ "Sharma", "Raj", "Father", "bride", "'+919876543210", "adult", "attending", "yes",
                            "2027-02-10", "14:30", "2027-02-15", nil, "train", "12951", "Pune" ])
    expect(rows[2][1, 7]).to eq([ "Sita", nil, "bride", "'+919876543210", "child", "attending", "no" ])
    expect(rows[2][8..]).to eq(rows[1][8..])
  end

  it "uses a separately travelling member's own plan" do
    household = create(:household, wedding: wedding, name: "Sharma", response: "attending")
    create(:travel_plan, household: household, arrival_on: Date.new(2027, 2, 10), station: "Pune")
    create(:guest, household: household, name: "Raj")
    sita = create(:guest, household: household, name: "Sita")
    create(:travel_plan, household: household, guest: sita, arrival_on: Date.new(2027, 2, 12), departure_on: nil, transport_mode: "flight", station: "Mumbai")

    rows = export.drop(1)
    expect(rows.map { |row| [ row[1], row[8], row[12], row[14] ] }).to eq([ [ "Raj", "2027-02-10", "train", "Pune" ], [ "Sita", "2027-02-12", "flight", "Mumbai" ] ])
  end

  it "has no meal summary or event columns" do
    household = create(:household, wedding: wedding, response: "attending")
    create(:guest, household: household)
    rows = export
    expect(rows.size).to eq(2)
    expect(rows.flatten.compact.join(" ")).not_to match(/meal|RSVP/i)
  end

  it "keeps a household with no guests visible" do
    create(:household, wedding: wedding, name: "Empty")
    expect(export[1].first(2)).to eq([ "Empty", nil ])
    expect(export[1][6]).to eq("pending")
  end

  it "prefixes cells that start with formula characters" do
    household = create(:household, wedding: wedding, name: "Sharma", phone: "+919876543210")
    create(:guest, household: household, name: '=HYPERLINK("x")')
    create(:guest, household: household, name: "@sum")
    create(:guest, household: household, name: "-1")
    create(:guest, household: household, name: "\tTab")
    create(:guest, household: household, name: "\rCR")

    names = export.drop(1).map { |row| row[1] }
    expect(names).to eq([ "'=HYPERLINK(\"x\")", "'@sum", "'-1", "'\tTab", "'\rCR" ])
    expect(export[1][4]).to eq("'+919876543210")
  end

  it "round-trips a Hindi and a 200-character name through import then export" do
    long = "ल" * 200
    csv = "household,guest\nशर्मा परिवार,राज\n#{long},Amit\n"
    expect(Guests::CsvImport.new(wedding, csv).commit).to eq(2)

    rows = export(wedding.households.order(:id))
    expect(rows[1].first(2)).to eq([ "शर्मा परिवार", "राज" ])
    expect(rows[2].first(2)).to eq([ long, "Amit" ])
  end

  it "does not run a query per household" do
    5.times do |i|
      household = create(:household, wedding: wedding, name: "H#{i}")
      guest = create(:guest, household: household)
      create(:travel_plan, household: household)
      create(:travel_plan, household: household, guest: guest, arrival_on: Date.new(2027, 2, 11))
    end
    scope = -> { Household.where(wedding_id: wedding.id) }
    described_class.call(wedding, scope.call)
    few = queries { described_class.call(wedding, scope.call.limit(1)) }
    many = queries { described_class.call(wedding, scope.call) }
    expect(many).to eq(few)
  end

  def queries(&)
    n = 0
    counter = ->(*, payload) { n += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &)
    n
  end
end

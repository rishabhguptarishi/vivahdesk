require "rails_helper"
require "csv"

RSpec.describe Guests::CsvExport do
  let(:wedding) { create(:wedding) }
  let!(:mehendi) { create(:event, wedding: wedding, name: "Mehendi") }
  let!(:sangeet) { create(:event, wedding: wedding, name: "Sangeet") }

  def export(households = wedding.households) = CSV.parse(described_class.call(wedding, households))

  it "writes one row per guest with invited events and an rsvp column per event" do
    household = create(:household, wedding: wedding, name: "Sharma", side: "bride", phone: "9876543210")
    create(:event_invitation, household: household, event: mehendi)
    raj = create(:guest, household: household, name: "Raj", meal_preference: "veg")
    create(:guest, household: household, name: "Sita", age_group: "child")
    Rsvps::Record.call(guest: raj, event: mehendi, status: "attending", source: "organizer", actor: create(:user))

    rows = export
    expect(rows[0]).to eq([ "household", "guest", "side", "phone", "age_group", "meal", "events", "RSVP Mehendi", "RSVP Sangeet" ])
    expect(rows[1]).to eq([ "Sharma", "Raj", "bride", "'+919876543210", "adult", "veg", "Mehendi", "attending", nil ])
    expect(rows[2]).to eq([ "Sharma", "Sita", "bride", "'+919876543210", "child", nil, "Mehendi", "pending", nil ])
  end

  it "follows with a blank row and a meal summary of people in attending households" do
    household = create(:household, wedding: wedding, name: "Sharma", response: "attending")
    create(:guest, household: household, name: "Raj", meal_preference: "jain")
    create(:guest, household: household, name: "Baby", age_group: "infant")
    declined = create(:household, wedding: wedding, name: "Gupta", response: "declined")
    create(:guest, household: declined, meal_preference: "veg")

    rows = export
    blank = rows.index([])
    expect(blank).to eq(4)
    summary = rows[(blank + 1)..]
    expect(summary).to include([ "Meals of people coming" ], [ "Jain", "1" ], [ "Vegetarian", "0" ], [ "Not specified", "1" ])
  end

  it "keeps a household with no guests visible" do
    create(:household, wedding: wedding, name: "Empty")
    expect(export[1].first(2)).to eq([ "Empty", nil ])
  end

  it "prefixes cells that start with formula characters" do
    household = create(:household, wedding: wedding, name: "Sharma", phone: "+919876543210")
    create(:guest, household: household, name: '=HYPERLINK("x")')
    create(:guest, household: household, name: "@sum")
    create(:guest, household: household, name: "-1")
    create(:guest, household: household, name: "\tTab")
    create(:guest, household: household, name: "\rCR")

    names = export.drop(1).first(5).map { |row| row[1] }
    expect(names).to eq([ "'=HYPERLINK(\"x\")", "'@sum", "'-1", "'\tTab", "'\rCR" ])
    expect(export[1][3]).to eq("'+919876543210")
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
    5.times { |i| create(:guest, household: create(:household, wedding: wedding, name: "H#{i}")) }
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

require "rails_helper"

RSpec.describe Ask::Tools::Organizer do
  let(:wedding) { create(:wedding, time_zone: "Asia/Kolkata") }
  let(:tools) { described_class.new(wedding:) }
  let!(:raj) { create(:household, wedding:, name: "Raj Sharma family", response: "attending", phone: "+919820012345", dietary_note: "No onion") }
  let!(:other_wedding_household) { create(:household, wedding: create(:wedding), name: "Raj Outsider") }

  def call(name, input = {}) = tools.call(name, input)

  it "lists exactly the organizer tools with strict closed schemas" do
    defs = tools.definitions
    expect(defs.map { |d| d[:name] }).to eq(%w[find_households household_details headcount arrivals departures events recent_changes])
    expect(defs).to all(include(strict: true))
    expect(defs.map { |d| d[:input_schema][:additionalProperties] }).to all(be false)
    expect(defs.find { |d| d[:name] == "find_households" }[:input_schema][:required]).to eq([ "name_query" ])
  end

  describe "find_households" do
    before { create(:guest, household: raj, name: "Meera Sharma") }

    it "matches household or member names, case-insensitively, within this wedding only" do
      expect(call("find_households", { "name_query" => "RAJ" })[:households].map { |h| h[:name] }).to eq([ "Raj Sharma family" ])
      hit = call("find_households", { "name_query" => "meera" })[:households].first
      expect(hit).to include(id: raj.id, name: "Raj Sharma family", response: "attending")
    end

    it "skips deleted households, treats % literally and caps at 20" do
      create(:household, wedding:, name: "Raj Gone", discarded_at: Time.current)
      expect(call("find_households", { "name_query" => "Raj Gone" })[:households]).to be_empty
      expect(call("find_households", { "name_query" => "%" })[:households]).to be_empty
      25.times { |i| create(:household, wedding:, name: "Patel #{i}") }
      result = call("find_households", { "name_query" => "Patel" })
      expect(result[:households].size).to eq(20)
      expect(result[:truncated]).to be true
    end
  end

  describe "household_details" do
    it "gives response, members, phones and travel" do
      meera = create(:guest, household: raj, name: "Meera Sharma", relation: "wife", phone: "+919820099999", main_contact: true)
      create(:travel_plan, household: raj, arrival_on: Date.new(2027, 2, 10), arrival_time: "09:30", transport_mode: "flight", transport_number: "AI101")
      create(:travel_plan, household: raj, guest: meera, arrival_on: Date.new(2027, 2, 11), departure_on: nil)
      result = call("household_details", { "household_id" => raj.id })
      expect(result).to include(id: raj.id, name: "Raj Sharma family", response: "attending", phone: "+919820012345", dietary_note: "No onion")
      expect(result[:members]).to contain_exactly(include(name: "Meera Sharma", relation: "wife", phone: "+919820099999", main_contact: true, age_group: "adult"))
      expect(result[:travel]).to include(
        include(for: "family", arrival_on: "2027-02-10", arrival_time: "09:30", transport_mode: "flight", transport_number: "AI101"),
        include(for: "Meera Sharma", arrival_on: "2027-02-11")
      )
    end

    it "does not find another wedding's household, a deleted one, or a missing one" do
      gone = create(:household, wedding:, discarded_at: Time.current)
      [ other_wedding_household.id, gone.id, 999_999_999 ].each do |id|
        expect { call("household_details", { "household_id" => id }) }.to raise_error(Ask::Tools::Error, /not found/)
      end
    end
  end

  it "headcount counts attending households only" do
    create(:guest, household: raj)
    create(:guest, household: raj, age_group: "child")
    declined = create(:household, wedding:, response: "declined")
    create(:guest, household: declined)
    expect(call("headcount")).to include(households_attending: 1, households_declined: 1, households_pending: 0, people: 2, adults: 1, children: 1)
  end

  describe "arrivals and departures" do
    before do
      create(:guest, household: raj, name: "Raj")
      create(:travel_plan, household: raj, arrival_on: Date.new(2027, 2, 10), arrival_time: "09:30", departure_on: Date.new(2027, 2, 15),
                           transport_mode: "flight", transport_number: "AI101")
      pending = create(:household, wedding:, response: "pending")
      create(:guest, household: pending)
      create(:travel_plan, household: pending, arrival_on: Date.new(2027, 2, 10))
    end

    it "lists attending households' rows in range" do
      rows = call("arrivals", { "from" => "2027-02-10", "to" => "2027-02-10" })[:rows]
      expect(rows).to eq([ { date: "2027-02-10", time: "09:30", household: "Raj Sharma family", household_id: raj.id, people: [ "Raj" ], count: 1,
                             transport_mode: "flight", transport_number: "AI101", station: nil, needs_parking: false } ])
      expect(call("arrivals", { "from" => "2027-02-11" })[:rows]).to be_empty
      expect(call("departures")[:rows].map { |r| r[:date] }).to eq([ "2027-02-15" ])
    end

    it "rejects bad dates and reversed ranges" do
      expect { call("arrivals", { "from" => "10/02/2027" }) }.to raise_error(Ask::Tools::Error, /from/)
      expect { call("arrivals", { "from" => "2027-02-30" }) }.to raise_error(Ask::Tools::Error, /from/)
      expect { call("arrivals", { "from" => "2027-02-12", "to" => "2027-02-10" }) }.to raise_error(Ask::Tools::Error, /before/)
    end

    it "caps the list at 50 rows and says so" do
      55.times do |i|
        h = create(:household, wedding:, name: "Cap #{i}", response: "attending")
        create(:guest, household: h)
        create(:travel_plan, household: h, arrival_on: Date.new(2027, 2, 12))
      end
      result = call("arrivals")
      expect(result[:rows].size).to eq(50)
      expect(result).to include(total: 56, truncated: true)
    end
  end

  it "events lists every event with times in the wedding zone and menus" do
    event = create(:event, wedding:, name: "Sangeet", starts_at: Time.utc(2027, 2, 10, 13, 0), venue_name: "Palace", visible_to_guests: false)
    create(:menu_item, event:, course: "starters", name: "Paneer tikka", diet: "veg")
    result = call("events")
    expect(result[:events]).to contain_exactly(include(name: "Sangeet", starts_at: "2027-02-10T18:30:00+05:30", venue: "Palace",
                                                       visible_to_guests: false,
                                                       menu: [ { course: "starters", name: "Paneer tikka", diet: "veg" } ]))
  end

  describe "recent_changes" do
    it "returns newest first, limited, hiding link-token fingerprints" do
      RsvpChange.create!(wedding:, household: raj, kind: "response", actor_label: "guest link", old_value: "pending", new_value: "attending")
      RsvpChange.create!(wedding:, household: raj, kind: "token_regenerated", actor_label: "Asha", old_value: "abc123", new_value: "def456")
      RsvpChange.create!(wedding: other_wedding_household.wedding, household: other_wedding_household, kind: "response", actor_label: "x")
      changes = call("recent_changes", { "limit" => 5 })[:changes]
      expect(changes.map { |c| c[:kind] }).to eq(%w[token_regenerated response])
      expect(changes.first).to include(household: "Raj Sharma family", actor: "Asha", old_value: nil, new_value: nil)
      expect(changes.last).to include(old_value: "pending", new_value: "attending")
      expect(call("recent_changes", { "limit" => 1 })[:changes].size).to eq(1)
    end

    it "defaults and bounds the limit" do
      expect { call("recent_changes", { "limit" => 0 }) }.to raise_error(Ask::Tools::Error, /limit/)
      expect { call("recent_changes", { "limit" => 51 }) }.to raise_error(Ask::Tools::Error, /limit/)
      expect(call("recent_changes")[:changes]).to eq([])
    end
  end

  describe "input validation" do
    it "rejects unknown tools, missing or mistyped fields, extra keys and over-long strings" do
      expect { call("drop_tables") }.to raise_error(Ask::Tools::Error, /unknown tool/)
      expect { call("find_households") }.to raise_error(Ask::Tools::Error, /name_query is required/)
      expect { call("find_households", { "name_query" => 5 }) }.to raise_error(Ask::Tools::Error, /name_query must be a string/)
      expect { call("find_households", { "name_query" => "" }) }.to raise_error(Ask::Tools::Error, /name_query/)
      expect { call("find_households", { "name_query" => "a" * 101 }) }.to raise_error(Ask::Tools::Error, /at most 100/)
      expect { call("find_households", { "name_query" => "a", "wedding_id" => 2 }) }.to raise_error(Ask::Tools::Error, /unexpected/)
      expect { call("household_details", { "household_id" => "7" }) }.to raise_error(Ask::Tools::Error, /household_id must be an integer/)
      expect { call("headcount", [ 1 ]) }.to raise_error(Ask::Tools::Error, /object/)
    end
  end
end

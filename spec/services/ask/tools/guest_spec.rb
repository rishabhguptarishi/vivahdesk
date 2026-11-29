require "rails_helper"

RSpec.describe Ask::Tools::Guest do
  let(:wedding) { create(:wedding, time_zone: "Asia/Kolkata") }
  let(:household) { create(:household, wedding:, name: "Shah family", response: "attending", phone: "+919820011111", dietary_note: "Jain") }
  let(:tools) { described_class.new(household:) }
  let!(:neighbour) { create(:household, wedding:, name: "Verma family", phone: "+919820022222") }

  it "offers only my_household and events, and no tool takes any input" do
    defs = tools.definitions
    expect(defs.map { |d| d[:name] }).to eq(%w[my_household events])
    expect(defs.map { |d| d[:input_schema][:properties] }).to all(eq({}))
    expect(defs).to all(include(strict: true))
  end

  it "my_household returns only the link's household with members and travel" do
    create(:guest, household: neighbour, name: "Verma Secret")
    create(:travel_plan, household: neighbour, arrival_on: Date.new(2027, 2, 9))
    meera = create(:guest, household:, name: "Meera Shah", relation: "mother", phone: "+919820033333", main_contact: true)
    create(:travel_plan, household:, arrival_on: Date.new(2027, 2, 10), transport_mode: "train", station: "Surat")
    result = tools.call("my_household", {})
    expect(result).to include(name: "Shah family", response: "attending", dietary_note: "Jain")
    expect(result[:members]).to eq([ { name: meera.name, relation: "mother", age_group: "adult", phone: "+919820033333", main_contact: true } ])
    expect(result[:travel]).to contain_exactly(include(for: "family", arrival_on: "2027-02-10", transport_mode: "train", station: "Surat"))
    expect(result.to_json).not_to include("Verma", "919820022222", household.token)
  end

  it "events returns only guest-visible events with menus" do
    visible = create(:event, wedding:, name: "Haldi", venue_name: "Garden", visible_to_guests: true, starts_at: Time.utc(2027, 2, 10, 4, 0))
    create(:menu_item, event: visible, name: "Poha", course: "mains", diet: "jain")
    create(:event, wedding:, name: "Family only", visible_to_guests: false)
    create(:event, wedding: create(:wedding), name: "Elsewhere", visible_to_guests: true)
    events = tools.call("events", {})[:events]
    expect(events).to contain_exactly(include(name: "Haldi", venue: "Garden", starts_at: "2027-02-10T09:30:00+05:30",
                                              menu: [ { course: "mains", name: "Poha", diet: "jain" } ]))
    expect(events.first).not_to have_key(:id)
    expect(events.first).not_to have_key(:visible_to_guests)
  end

  it "has no organizer tools, whatever the model asks for" do
    %w[find_households household_details headcount arrivals departures recent_changes].each do |name|
      expect { tools.call(name, {}) }.to raise_error(Ask::Tools::Error, /unknown tool/)
    end
  end

  it "rejects any input at all" do
    expect { tools.call("my_household", { "household_id" => neighbour.id }) }.to raise_error(Ask::Tools::Error, /unexpected/)
  end

  it "stops answering once the household is deleted" do
    household.discard!
    expect { tools.call("my_household", {}) }.to raise_error(Ask::Tools::Error, /not found/)
  end
end

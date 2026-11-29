require "rails_helper"

RSpec.describe Calendar::GoogleLink do
  let(:wedding) { create(:wedding, title: "Asha & Ravi", time_zone: "Asia/Kolkata") }
  let(:event) do
    create(:event, wedding:, name: "Sangeet", starts_at: Time.utc(2027, 2, 10, 13, 30), ends_at: Time.utc(2027, 2, 10, 17, 0),
                   venue_name: "Palace, Jaipur", address: "1 Fort Rd", dress_code: "Traditional")
  end

  def params_of(url) = Rack::Utils.parse_query(URI(url).query)

  it "builds a template link with the exact fields" do
    url = described_class.for(event)
    expect(url).to start_with("https://calendar.google.com/calendar/render?")
    expect(params_of(url)).to eq(
      "action" => "TEMPLATE",
      "text" => "Sangeet — Asha & Ravi",
      "dates" => "20270210T133000Z/20270210T170000Z",
      "ctz" => "Asia/Kolkata",
      "location" => "Palace, Jaipur, 1 Fort Rd",
      "details" => "Dress code: Traditional\nAsha & Ravi"
    )
  end

  it "shows 19:00 India time as 13:30 UTC" do
    expect(params_of(described_class.for(event))["dates"]).to start_with("20270210T133000Z/")
  end

  it "ends three hours after the start when there is no end time" do
    event.update!(ends_at: nil)
    expect(params_of(described_class.for(event))["dates"]).to eq("20270210T133000Z/20270210T163000Z")
  end

  it "omits blank location and dress code" do
    event.update!(venue_name: nil, address: nil, dress_code: nil)
    params = params_of(described_class.for(event))
    expect(params["location"]).to be_nil
    expect(params["details"]).to eq("Asha & Ravi")
  end

  it "url-encodes values so they cannot add parameters" do
    event.update!(name: "A&b=c#d")
    url = described_class.for(event)
    expect(url).not_to include("A&b")
    expect(params_of(url)["text"]).to eq("A&b=c#d — Asha & Ravi")
  end
end

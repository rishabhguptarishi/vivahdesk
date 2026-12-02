require "rails_helper"

RSpec.describe Maps do
  it "builds a search link with the place" do
    expect(Maps.url(address: "Taj Falaknuma, Hyderabad", place_id: "ChIJ123"))
      .to eq("https://www.google.com/maps/search/?api=1&query=Taj%20Falaknuma%2C%20Hyderabad&query_place_id=ChIJ123")
  end

  it "leaves the place out when there is none" do
    expect(Maps.url(address: "Udaipur", place_id: "")).to eq("https://www.google.com/maps/search/?api=1&query=Udaipur")
  end

  it "is nil without an address" do
    expect(Maps.url(address: "  ", place_id: "ChIJ123")).to be_nil
  end
end

require "rails_helper"
require "csv"

RSpec.describe Weddings::Exporter do
  let(:wedding) { create(:wedding, title: "Asha & Ravi") }
  let(:event) { create(:event, wedding:, name: "=cmd|calc") }
  let(:household) { create(:household, wedding:, name: "शर्मा परिवार") }
  let!(:guest) { create(:guest, household:, name: "राज शर्मा") }

  before do
    create(:event_invitation, household:, event:)
    Rsvps::Record.call(guest:, event:, status: "attending", source: "organizer", actor: create(:user))
    wedding.cover_image.attach(io: StringIO.new("img"), filename: "cover.png", content_type: "image/png")
  end

  def entries
    path = described_class.call(wedding)
    Zip::File.open(path.to_s) { |zip| zip.entries.to_h { |e| [ e.name, e.get_input_stream.read.force_encoding("UTF-8") ] } }
  ensure
    FileUtils.rm_rf(path.dirname) if path
  end

  it "returns a zip with every data file and the cover image" do
    expect(entries.keys).to contain_exactly("events.csv", "households.csv", "guests.csv", "rsvps.csv",
                                            "rsvp_changes.csv", "wedding.json", "cover.png")
  end

  it "keeps Hindi names intact" do
    rows = CSV.parse(entries["guests.csv"].delete_prefix("﻿"), headers: true)
    expect(rows.first["name"]).to eq("राज शर्मा")
    expect(entries["households.csv"]).to include("शर्मा परिवार")
  end

  it "guards formula cells" do
    expect(entries["events.csv"]).to include("'=cmd|calc")
    expect(entries["rsvps.csv"]).to include("'=cmd|calc")
  end

  it "describes the wedding as JSON without guest link tokens" do
    json = JSON.parse(entries["wedding.json"])
    expect(json).to include("title" => "Asha & Ravi", "slug" => wedding.slug)
    expect(entries["households.csv"]).not_to include(household.token)
  end

  it "names the cover entry fixed, so a hostile file name cannot collide with a csv" do
    wedding.cover_image.attach(io: StringIO.new("img"), filename: "guests.csv", content_type: "image/png")
    expect(entries.keys).to contain_exactly("events.csv", "households.csv", "guests.csv", "rsvps.csv",
                                            "rsvp_changes.csv", "wedding.json", "cover.csv")
    expect(entries["guests.csv"]).to include("राज शर्मा")
  end

  it "omits the cover image when none is attached" do
    wedding.cover_image.purge
    expect(entries.keys).not_to include("cover.png")
  end
end

require "rails_helper"

RSpec.describe Calendar::Ics do
  include ActiveSupport::Testing::TimeHelpers

  let(:wedding) { create(:wedding, title: "Asha & Ravi", time_zone: "Asia/Kolkata") }
  let!(:event) do
    create(:event, wedding:, name: "Sangeet; night", starts_at: Time.utc(2027, 2, 10, 13, 30), ends_at: Time.utc(2027, 2, 10, 17, 0),
                   venue_name: "Palace, Jaipur", address: "1 Fort Rd\nPink City", dress_code: "Traditional")
  end

  def ics(events = [ event ]) = described_class.for(wedding, events)

  # Undo folding: a CRLF followed by one space continues the previous line.
  def unfolded(text) = text.gsub("\r\n ", "").split("\r\n")

  it "is a CRLF calendar with the required headers" do
    text = freeze_time { ics }
    expect(text).to start_with("BEGIN:VCALENDAR\r\nVERSION:2.0\r\n")
    expect(text).to end_with("END:VCALENDAR\r\n")
    expect(text.gsub("\r\n", "")).not_to match(/[\r\n]/)
    lines = unfolded(text)
    expect(lines).to include("CALSCALE:GREGORIAN", "PRODID:-//Wedding Manager//Events//EN")
  end

  it "writes one VEVENT per event with a stable UID and UTC times" do
    second = create(:event, wedding:, name: "Reception", ends_at: nil, starts_at: Time.utc(2027, 2, 11, 14, 0))
    lines = travel_to(Time.utc(2026, 12, 1, 8, 5, 9)) { unfolded(ics([ event, second ])) }

    expect(lines.count("BEGIN:VEVENT")).to eq(2)
    expect(lines).to include("UID:event-#{event.id}@#{Rails.configuration.x.app_host}",
                             "DTSTAMP:20261201T080509Z", "DTSTART:20270210T133000Z", "DTEND:20270210T170000Z")
    expect(lines).to include("UID:event-#{second.id}@#{Rails.configuration.x.app_host}", "DTEND:20270211T170000Z")
  end

  it "escapes backslash, semicolon, comma and newlines in text values" do
    lines = unfolded(ics)
    expect(lines).to include('SUMMARY:Sangeet\; night — Asha & Ravi')
    expect(lines).to include("LOCATION:Palace\\, Jaipur\\, 1 Fort Rd\\nPink City")
    expect(lines).to include("DESCRIPTION:Dress code: Traditional\\nAsha & Ravi")
    event.update!(venue_name: "a\\b")
    expect(unfolded(ics)).to include("LOCATION:a\\\\b\\, 1 Fort Rd\\nPink City")
  end

  it "folds lines at 75 octets without splitting a multi-byte character" do
    event.update!(venue_name: "जयपुर महल " * 20, name: "संगीत " * 15)
    raw = ics.split("\r\n")
    expect(raw.map(&:bytesize).max).to be <= 75
    raw.each { |line| expect(line).to be_valid_encoding }
    expect(raw.any? { |line| line.start_with?(" ") }).to be(true)
    expect(unfolded(ics).find { |l| l.start_with?("LOCATION:") }).to eq("LOCATION:#{("जयपुर महल " * 20 + ', 1 Fort Rd').gsub(',', '\\,')}\\nPink City")
  end

  it "contains no household link or guest data" do
    household = create(:household, wedding:, name: "Secret Family")
    create(:guest, household:, name: "Hidden Guest")
    text = ics
    expect(text).not_to include(household.token, "Secret Family", "Hidden Guest", "/i/")
  end

  it "omits empty optional fields" do
    event.update!(venue_name: nil, address: nil, dress_code: nil)
    lines = unfolded(ics)
    expect(lines.grep(/\ALOCATION/)).to be_empty
    expect(lines).to include("DESCRIPTION:Asha & Ravi")
  end
end

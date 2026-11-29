require "rails_helper"

RSpec.describe Travel::Schedule do
  let(:wedding) { create(:wedding) }
  let(:feb10) { Date.new(2027, 2, 10) }

  def attending(name: "Sharma family", **attrs) = create(:household, wedding: wedding, name: name, response: "attending", **attrs)

  def query_count
    count = 0
    counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
    count
  end

  it "gives a separately travelling member their own row" do
    h = attending
    a, b, c, d = Array.new(4) { |i| create(:guest, household: h, name: "M#{i}") }
    create(:travel_plan, household: h, arrival_on: feb10, arrival_time: "09:30", transport_mode: "train",
                         transport_number: "12951", station: "Mumbai Central", needs_parking: true)
    create(:travel_plan, household: h, guest: d, arrival_on: feb10 + 1, arrival_time: nil, transport_mode: "flight")

    rows = described_class.new(wedding).arrivals
    expect(rows.map { |r| [ r.date, r.count, r.people ] }).to eq([ [ feb10, 3, %w[M0 M1 M2] ], [ feb10 + 1, 1, %w[M3] ] ])
    expect(rows.first).to have_attributes(household: h, transport_mode: "train", transport_number: "12951",
                                          station: "Mumbai Central", needs_parking: true)
    expect(rows.first.time.strftime("%H:%M")).to eq("09:30")
    expect(rows.last.time).to be_nil
    expect([ a, b, c ].size).to eq(3)
  end

  it "sorts by date, then time with unknown last, then household name" do
    [ [ "Zed", "10:00" ], [ "Amy", nil ], [ "Bob", "08:00" ], [ "Cal", "10:00" ] ].each do |name, time|
      h = attending(name: name)
      create(:guest, household: h)
      create(:travel_plan, household: h, arrival_on: feb10, arrival_time: time)
    end
    expect(described_class.new(wedding).arrivals.map { |r| r.household.name }).to eq(%w[Bob Cal Zed Amy])
  end

  it "excludes declined, pending and discarded households" do
    %w[declined pending].each do |response|
      h = create(:household, wedding: wedding, response: response)
      create(:guest, household: h)
      create(:travel_plan, household: h)
    end
    gone = attending(discarded_at: Time.current)
    create(:guest, household: gone)
    create(:travel_plan, household: gone)
    expect(described_class.new(wedding).arrivals).to eq([])
  end

  it "filters by date range inclusively" do
    [ feb10, feb10 + 2, feb10 + 4 ].each_with_index do |date, i|
      h = attending(name: "H#{i}")
      create(:guest, household: h)
      create(:travel_plan, household: h, arrival_on: date)
    end
    rows = described_class.new(wedding).arrivals(from: feb10 + 2, to: feb10 + 4)
    expect(rows.map(&:date)).to eq([ feb10 + 2, feb10 + 4 ])
    expect(described_class.new(wedding).arrivals(from: feb10 + 3).map(&:date)).to eq([ feb10 + 4 ])
  end

  it "lists departures from departure dates" do
    h = attending
    create(:guest, household: h)
    create(:travel_plan, household: h, arrival_on: feb10, departure_on: feb10 + 5, departure_time: "18:00")
    rows = described_class.new(wedding).departures
    expect(rows.map(&:date)).to eq([ feb10 + 5 ])
    expect(rows.first.time.strftime("%H:%M")).to eq("18:00")
  end

  it "skips households with no plan or no date" do
    h = attending
    create(:guest, household: h)
    create(:travel_plan, household: h, arrival_on: nil, departure_on: nil)
    attending(name: "No plan").tap { |x| create(:guest, household: x) }
    expect(described_class.new(wedding).arrivals).to eq([])
  end

  it "does not grow with the number of households" do
    build = lambda do |n|
      n.times do |i|
        h = attending(name: "H#{SecureRandom.hex(3)}#{i}")
        create(:guest, household: h)
        m = create(:guest, household: h)
        create(:travel_plan, household: h, arrival_on: feb10)
        create(:travel_plan, household: h, guest: m, arrival_on: feb10)
      end
    end
    build.call(3)
    small = query_count { described_class.new(wedding).arrivals }
    build.call(7)
    expect(query_count { described_class.new(wedding).arrivals }).to eq(small)
  end
end

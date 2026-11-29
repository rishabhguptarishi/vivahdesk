require "rails_helper"
require "csv"

RSpec.describe "Arrivals and departures", type: :request do
  let(:wedding) { create(:wedding, time_zone: "Asia/Kolkata") }
  let(:user) { create(:user) }
  let(:feb10) { Date.new(2027, 2, 10) }

  def plan_for(name, arrival_on: feb10, **attrs)
    h = create(:household, wedding: wedding, name: name, response: "attending")
    create(:guest, household: h, name: "Priya Mehta")
    create(:travel_plan, household: h, arrival_on: arrival_on, departure_on: arrival_on + 4, **attrs)
    h
  end

  before { create(:membership, user: user, wedding: wedding, role: "organizer") }

  it "shows arrivals with pickup details" do
    plan_for("Mehta family", arrival_time: "09:30", transport_mode: "train", transport_number: "12951", station: "Mumbai Central")
    sign_in(user)
    get wedding_arrivals_path(wedding)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Mehta family", "Priya Mehta", "12951", "Mumbai Central", "09:30")
  end

  it "shows departures when asked and filters by date" do
    plan_for("Mehta family")
    plan_for("Late family", arrival_on: feb10 + 6)
    sign_in(user)
    get wedding_arrivals_path(wedding, kind: "departures", to: (feb10 + 5).iso8601)
    expect(response.body).to include("Mehta family")
    expect(response.body).not_to include("Late family")
  end

  it "ignores an unparseable date and an unknown kind" do
    plan_for("Mehta family")
    sign_in(user)
    get wedding_arrivals_path(wedding, kind: "bogus", from: "nope")
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Mehta family")
  end

  it "does not 500 on garbage or over-long date params" do
    plan_for("Mehta family")
    sign_in(user)
    get wedding_arrivals_path(wedding, from: "2" * 300, to: "not-a-date")
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Mehta family")
  end

  it "exports CSV with the formula guard and a slug and kind filename" do
    plan_for("=cmd|' /C calc'!A0", transport_mode: "train")
    sign_in(user)
    get wedding_arrivals_path(wedding, kind: "arrivals", format: :csv)
    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("text/csv")
    expect(response.headers["Content-Disposition"]).to include("#{wedding.slug}-arrivals")
    rows = CSV.parse(response.body.delete_prefix("﻿"))
    expect(rows.size).to eq(2)
    expect(rows[1]).to include("'=cmd|' /C calc'!A0", "Priya Mehta", feb10.iso8601)
  end

  it "404s for a non-member" do
    other = create(:wedding)
    sign_in(user)
    get wedding_arrivals_path(other)
    expect(response).to have_http_status(:not_found)
  end
end

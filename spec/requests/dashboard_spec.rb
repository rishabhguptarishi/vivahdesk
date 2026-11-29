require "rails_helper"

RSpec.describe "Dashboard", type: :request do
  let(:wedding) { create(:wedding, time_zone: "Asia/Kolkata", starts_on: Date.current + 10) }
  let(:user) { create(:user) }

  %w[owner organizer].each do |role|
    it "shows headcounts, countdown and recent activity to an #{role}" do
      create(:membership, user: user, wedding: wedding, role: role)
      event = create(:event, wedding: wedding, name: "Sangeet night")
      household = create(:household, wedding: wedding, name: "Mehta family")
      create(:event_invitation, household: household, event: event)
      guest = create(:guest, household: household, name: "Priya Mehta")
      Rsvps::Record.call(guest: guest, event: event, status: "attending", source: "organizer", actor: user)
      sign_in(user)

      get wedding_dashboard_path(wedding)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Sangeet night", "10 days to go", "Recent activity", "Priya Mehta", "Pending to Attending", user.name)
    end
  end

  it "hides the countdown when the wedding date has passed" do
    create(:membership, user: user, wedding: wedding)
    wedding.update_columns(starts_on: Date.current - 1, ends_on: Date.current)
    sign_in(user)
    get wedding_dashboard_path(wedding)
    expect(response.body).not_to include("to go")
  end

  it "404s for a non-member" do
    sign_in(user)
    get wedding_dashboard_path(wedding)
    expect(response).to have_http_status(:not_found)
  end

  it "is linked from the wedding page" do
    create(:membership, user: user, wedding: wedding)
    sign_in(user)
    get wedding_path(wedding)
    expect(response.body).to include(wedding_dashboard_path(wedding))
  end
end

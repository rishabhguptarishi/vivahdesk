require "rails_helper"

RSpec.describe "Dashboard", type: :request do
  let(:wedding) { create(:wedding, time_zone: "Asia/Kolkata", starts_on: Date.current + 10) }
  let(:user) { create(:user) }

  %w[owner organizer].each do |role|
    it "shows family headcount, arrivals per day, countdown and recent activity to an #{role}" do
      create(:membership, user: user, wedding: wedding, role: role)
      household = create(:household, wedding: wedding, name: "Mehta family", response: "attending")
      create(:guest, household: household, name: "Priya Mehta")
      create(:guest, household: household, name: "Little Mehta", age_group: "infant")
      create(:travel_plan, household: household, arrival_on: wedding.starts_on - 1)
      RsvpChange.create!(wedding: wedding, household: household, kind: "response", actor_label: user.name)
      sign_in(user)

      get wedding_dashboard_path(wedding)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("10 days to go", "Recent activity", "Mehta family", "Family response changed",
                                       I18n.t("weddings.dashboards.show.arrivals_per_day"), wedding_arrivals_path(wedding),
                                       I18n.l(wedding.starts_on - 1, format: :long))
      expect(response.body).not_to include("Sangeet")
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

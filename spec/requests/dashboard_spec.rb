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

  it "caps the list at 60 days for a very long wedding" do
    create(:membership, user: user, wedding: wedding)
    wedding.update_columns(ends_on: wedding.starts_on + 200)
    household = create(:household, wedding: wedding, response: "attending")
    create(:guest, household: household)
    create(:travel_plan, household: household, arrival_on: wedding.starts_on, departure_on: nil)
    sign_in(user)
    get wedding_dashboard_path(wedding)
    expect(response.body.scan("justify-between").size).to eq(60)
  end

  it "widens the per-day list for early and late arrivals within the 60-day cap" do
    create(:membership, user: user, wedding: wedding)
    wedding.update_columns(ends_on: wedding.starts_on + 2)
    household = create(:household, wedding: wedding, response: "attending")
    create(:guest, household: household)
    create(:travel_plan, household: household, arrival_on: wedding.starts_on - 10, departure_on: nil)
    other = create(:household, wedding: wedding, response: "attending")
    create(:guest, household: other)
    create(:travel_plan, household: other, arrival_on: wedding.starts_on - 60, departure_on: nil)
    sign_in(user)
    get wedding_dashboard_path(wedding)
    expect(response.body).to include(I18n.l(wedding.starts_on - 10, format: :long))
    expect(response.body.scan("justify-between").size).to be <= 60
  end

  it "never builds an unbounded list when stored dates are outliers" do
    create(:membership, user: user, wedding: wedding)
    wedding.update_columns(ends_on: wedding.starts_on + 2)
    household = create(:household, wedding: wedding, response: "attending")
    create(:guest, household: household)
    build(:travel_plan, household: household, arrival_on: Date.new(1, 1, 1), departure_on: nil).save!(validate: false)
    sign_in(user)
    get wedding_dashboard_path(wedding)
    expect(response).to have_http_status(:ok)
    expect(response.body.scan("justify-between").size).to be <= 60
  end

  it "hides the countdown when the wedding date has passed" do
    create(:membership, user: user, wedding: wedding)
    wedding.update_columns(starts_on: Date.current - 1, ends_on: Date.current)
    sign_in(user)
    get wedding_dashboard_path(wedding)
    expect(response.body).not_to include("to go")
  end

  describe "planning summary" do
    let(:today) { Time.current.in_time_zone(wedding.time_zone).to_date }

    before do
      create(:membership, user: user, wedding: wedding)
      sign_in(user)
    end

    it "shows the open task count, up to 5 overdue tasks and up to 5 payments overdue or due within 14 days, with links" do
      7.times { |i| create(:checklist_task, wedding:, title: "Late task #{i}", due_on: today - 1 - i) }
      create(:checklist_task, wedding:, title: "Future task", due_on: today + 3)
      create(:checklist_task, wedding:, title: "Finished late", due_on: today - 2, done_at: Time.current)
      vendor = create(:vendor, wedding:, name: "Royal Decor", category: "decor")
      create(:payment, wedding:, vendor:, label: "Decor advance", amount_rupees: 150_000, due_on: today - 2, side: "groom")
      5.times { |i| create(:payment, wedding:, label: "Soon #{i}", due_on: today + 1 + i) }
      create(:payment, wedding:, label: "Far away", due_on: today + 30)
      create(:payment, wedding:, label: "Settled", due_on: today - 3, paid_on: today - 1)

      get wedding_dashboard_path(wedding)

      body = response.body
      expect(body).to include(I18n.t("weddings.dashboards.show.planning"), "8 open tasks")
      expect(body.scan("Late task").size).to eq(5)
      expect(body).to include("Late task 6", "Late task 2")
      expect(body).not_to include("Late task 1<", "Future task", "Finished late")
      expect(body).to include("Royal Decor", "₹1,50,000", CGI.escapeHTML(I18n.t("weddings.sides.groom")), I18n.l(today - 2, format: :long))
      expect(body.scan(/Soon \d/).size).to eq(4)
      expect(body).not_to include("Far away", "Settled")
      expect(body).to include(wedding_checklist_tasks_path(wedding, filter: "overdue"), wedding_budget_path(wedding))
    end

    it "shows an empty state with links to checklist, budget and vendors when there are none" do
      get wedding_dashboard_path(wedding)

      expect(response.body).to include(I18n.t("weddings.dashboards.show.planning_empty"),
                                       wedding_checklist_tasks_path(wedding), wedding_budget_path(wedding), wedding_vendors_path(wedding))
    end

    it "keeps definition terms inside a list and uses the wedding's side labels" do
      wedding.update!(groom_side_label: "Ladkewale")
      create(:checklist_task, wedding:, title: "Open one")
      create(:payment, wedding:, label: "Tent", due_on: today + 1, side: "groom")
      get wedding_dashboard_path(wedding)
      doc = Nokogiri::HTML(response.body)
      expect(doc.css("dt").reject { |dt| dt.ancestors("dl").any? }).to be_empty
      expect(doc.text).to include("1 open task", "Ladkewale")
    end

    it "does not show another wedding's planning" do
      create(:checklist_task, title: "Elsewhere task", due_on: today - 1)
      create(:payment, label: "Elsewhere payment", due_on: today - 1)
      get wedding_dashboard_path(wedding)
      expect(response.body).not_to include("Elsewhere")
    end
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

require "rails_helper"

RSpec.describe "Change history of every kind", type: :request do
  let(:user) { create(:user) }
  let(:wedding) { create(:wedding) }
  let(:household) { create(:household, wedding:, name: "Mehta family") }

  def log(kind, old_value: nil, new_value: nil)
    RsvpChange.create!(wedding:, household:, kind:, actor_label: "Asha Organizer", old_value:, new_value:)
  end

  def count_queries
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
    count
  end

  before do
    create(:membership, user:, wedding:)
    sign_in(user)
  end

  %w[en hi].each do |locale|
    it "renders every kind, legacy per-event answers included, in #{locale}" do
      RsvpChange::KINDS.each { |kind| log(kind, old_value: "pending", new_value: "attending") }

      get edit_wedding_household_rsvp_path(wedding, household, locale:)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(I18n.t("weddings.households.history.legacy_answer", old: I18n.t("guests.statuses.pending", locale:),
                                                                                        new: I18n.t("guests.statuses.attending", locale:), locale:))

      # The dashboard shows the 10 latest changes, so look at the kinds in batches.
      RsvpChange::KINDS.each_slice(10) do |kinds|
        RsvpChange.delete_all
        kinds.each { |kind| log(kind, old_value: "pending", new_value: "attending") }
        get wedding_dashboard_path(wedding, locale:)
        expect(response).to have_http_status(:ok)
        kinds.each { |kind| expect(response.body).to include(I18n.t("weddings.dashboards.show.kinds.#{kind}", locale:)) }
      end
    end
  end

  it "loads the recent activity without a query per row" do
    log("rsvp", old_value: "pending", new_value: "attending")
    get wedding_dashboard_path(wedding)
    few = count_queries { get wedding_dashboard_path(wedding) }
    6.times { log("response", old_value: "pending", new_value: "attending") }
    expect(count_queries { get wedding_dashboard_path(wedding) }).to eq(few)
  end

  it "shows the number an approved request replaced" do
    log("request_approved", old_value: "+91 98•••••321", new_value: "Sita: +91 98•••••222")
    get edit_wedding_household_rsvp_path(wedding, household)
    expect(response.body).to include("(replaced +91 98•••••321)")
  end
end

require "rails_helper"

RSpec.describe "Organizer guest requests", type: :request do
  let(:wedding) { create(:wedding) }
  let(:organizer) { create(:user) }

  before do
    create(:membership, user: organizer, wedding:, role: "organizer")
    sign_in(organizer)
  end

  it "lists pending requests with the full number and the family" do
    household = create(:household, wedding:, name: "Sharma")
    create(:guest_request, wedding:, kind: "number_change", household:, phone: "+919811111222", name: "Sita")
    get wedding_guest_requests_path(wedding)
    expect(response.body).to include("+919811111222", "Sita", "Sharma")
  end

  it "lets an organizer approve a join" do
    request = create(:guest_request, wedding:, kind: "join", phone: "+919811111222", name: "Ravi")
    post approve_wedding_guest_request_path(wedding, request), params: { household_id: "" }
    expect(response).to redirect_to(wedding_guest_requests_path(wedding))
    expect(request.reload).to be_approved
    expect(Guest.find_by(phone: "+919811111222").household.name).to eq("Ravi")
  end

  it "joins the family picked in the select and creates no new household" do
    household = create(:household, wedding:, name: "Sharma")
    request = create(:guest_request, wedding:, kind: "join", phone: "+919811111222", name: "Ravi")
    expect { post approve_wedding_guest_request_path(wedding, request), params: { household_id: household.id } }
      .not_to change(Household, :count)
    expect(Guest.find_by(phone: "+919811111222").household).to eq(household)
  end

  it "offers one family select for a join, whose blank option creates a new family, and no radios" do
    create(:household, wedding:, name: "Sharma")
    create(:guest_request, wedding:, kind: "join", phone: "+919811111222", name: "Ravi")
    get wedding_guest_requests_path(wedding)
    doc = Nokogiri::HTML(response.body)
    expect(doc.css("input[type=radio]")).to be_empty
    expect(doc.css("select[name=household_id] option").map(&:text)).to eq([ "Create a new family", "Sharma" ])
  end

  it "labels a member's existing number as replaced, and hides approve for a discarded family" do
    household = create(:household, wedding:)
    create(:guest, household:, name: "Sita", phone: "+919876500321")
    create(:guest_request, wedding:, kind: "number_change", household:, phone: "+919811111222")
    get wedding_guest_requests_path(wedding)
    expect(response.body).to include("replaces +91 98•••••321")

    household.discard!
    get wedding_guest_requests_path(wedding)
    expect(response.body).to include(I18n.t("weddings.guest_requests.request.family_gone"))
    expect(response.body).not_to include(approve_wedding_guest_request_path(wedding, GuestRequest.last))
  end

  it "approves a number change onto the chosen member" do
    household = create(:household, wedding:)
    sita = create(:guest, household:, name: "Sita")
    request = create(:guest_request, wedding:, kind: "number_change", household:, phone: "+919811111222")
    post approve_wedding_guest_request_path(wedding, request), params: { guest_id: sita.id }
    expect(sita.reload.phone).to eq("+919811111222")
  end

  it "shows the reason when the number was taken meanwhile" do
    create(:guest, household: create(:household, wedding:), phone: "+919811111222", name: "Mohan")
    request = create(:guest_request, wedding:, kind: "join", phone: "+919811111222", name: "Ravi")
    post approve_wedding_guest_request_path(wedding, request)
    expect(response).to redirect_to(wedding_guest_requests_path(wedding))
    expect(flash[:alert]).to include("Mohan")
    expect(request.reload).to be_pending
  end

  it "shows an alert when the family of a number change is gone" do
    household = create(:household, wedding:)
    request = create(:guest_request, wedding:, kind: "number_change", household:)
    household.destroy!
    post approve_wedding_guest_request_path(wedding, request)
    expect(flash[:alert]).to be_present
    expect(request.reload).to be_pending
  end

  it "does not decide a request twice" do
    request = create(:guest_request, wedding:, status: "declined")
    post approve_wedding_guest_request_path(wedding, request)
    expect(flash[:alert]).to eq(I18n.t("weddings.guest_requests.already_decided"))
    expect(request.reload).to be_declined
  end

  it "lets an organizer decline, and the guest sees it on next verify" do
    request = create(:guest_request, wedding:, kind: "join", phone: "+919811111222", name: "Ravi")
    post decline_wedding_guest_request_path(wedding, request)
    expect(request.reload.status).to eq("declined")
    reset!
    verify_unknown(wedding, "9811111222")
    get guest_lookup_path(invite_token: wedding.invite_token)
    expect(response.body).to include("could not approve this")
  end

  it "hides another wedding's requests" do
    other = create(:guest_request)
    post approve_wedding_guest_request_path(wedding, other)
    expect(response).to have_http_status(:not_found)
  end

  it "shows the pending count on the wedding page and the dashboard" do
    create(:guest_request, wedding:)
    get wedding_path(wedding)
    expect(response.body).to include("Requests", ">1<")
    get wedding_dashboard_path(wedding)
    expect(response.body).to include("Requests", ">1<")
  end
end

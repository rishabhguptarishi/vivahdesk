require "rails_helper"

RSpec.describe "Guest find your family", type: :request do
  let(:wedding) { create(:wedding) }
  let(:token) { wedding.invite_token }
  let!(:sharma) { create(:household, wedding:, name: "Sharma family") }

  before do
    create(:guest, household: sharma, name: "Raj Sharma", phone: "+919876543210")
    create(:guest, household: sharma, name: "Aarav Sharma", phone: "+919876500321")
  end

  it "redirects to login without a verified number and creates nothing" do
    get guest_lookup_path(invite_token: token)
    expect(response).to redirect_to(new_guest_login_path(invite_token: token))
    post guest_lookup_path(invite_token: token), params: { name: "Raj Sharma" }
    expect(response).to redirect_to(new_guest_login_path(invite_token: token))
    post guest_requests_path(invite_token: token), params: { kind: "join", name: "Ravi" }
    expect(response).to redirect_to(new_guest_login_path(invite_token: token))
    expect(GuestRequest.count).to eq(0)
  end

  it "submits the name search without Turbo, because the results are rendered, not redirected" do
    verify_unknown(wedding, "9300011122")
    get guest_lookup_path(invite_token: token)
    form = Nokogiri::HTML(response.body).at_css("form[action$='/find']")
    expect(form["data-turbo"]).to eq("false")
  end

  it "skips Rails' origin check, since no-referrer pages post native forms with Origin: null" do
    expect(Guest::LookupsController.forgery_protection_origin_check).to be(false)
    expect(Guest::RsvpsController.forgery_protection_origin_check).to be(false)
    expect(ApplicationController.forgery_protection_origin_check).to be(true)
  end

  it "sends a verified unknown number to the lookup page" do
    guest_log_in(wedding, "9811111222")
    expect(response).to redirect_to(guest_lookup_path(invite_token: token))
  end

  it "shows matching families with masked numbers and never other member names" do
    verify_unknown(wedding, "9811111222")
    post guest_lookup_path(invite_token: token), params: { name: "Raj Sharma" }
    expect(response.body).to include("Sharma family", "+91 98•••••210", "+91 98•••••321")
    expect(response.body).not_to include("Aarav")
    expect(response.body).not_to include("9876543210")
    expect(response.body).to include("Ask to add my number to this family", "ask to join")
  end

  it "lets a verified unknown number ask to join and then shows the waiting page" do
    verify_unknown(wedding, "9811111222")
    post guest_requests_path(invite_token: token), params: { kind: "join", name: "Ravi", note: "College friend" }
    expect(GuestRequest.last).to have_attributes(kind: "join", phone: "+919811111222", status: "pending")
    expect(response).to redirect_to(guest_lookup_path(invite_token: token))
    expect(response).to have_http_status(:see_other)
    follow_redirect!
    expect(response.body).to include("waiting for the hosts")
  end

  it "creates a number change request for a family" do
    verify_unknown(wedding, "9811111222")
    post guest_requests_path(invite_token: token), params: { kind: "number_change", household_id: sharma.id, name: "Raj Sharma" }
    expect(GuestRequest.last).to have_attributes(kind: "number_change", household: sharma)
  end

  it "shows the waiting page for a duplicate pending request instead of failing" do
    verify_unknown(wedding, "9811111222")
    create(:guest_request, wedding:, phone: "+919811111222")
    post guest_requests_path(invite_token: token), params: { kind: "join", name: "Ravi" }
    follow_redirect!
    expect(response.body).to include("waiting for the hosts")
    expect(GuestRequest.count).to eq(1)
  end

  it "survives the unique index when validation is raced" do
    verify_unknown(wedding, "9811111222")
    allow_any_instance_of(GuestRequest).to receive(:save).and_raise(ActiveRecord::RecordNotUnique)
    post guest_requests_path(invite_token: token), params: { kind: "join", name: "Ravi" }
    expect(response).to redirect_to(guest_lookup_path(invite_token: token))
  end

  it "re-renders with an error for a blank name" do
    verify_unknown(wedding, "9811111222")
    post guest_requests_path(invite_token: token), params: { kind: "join", name: " " }
    expect(response).to have_http_status(:unprocessable_content)
    expect(GuestRequest.count).to eq(0)
  end

  it "never searches families from a failing request" do
    verify_unknown(wedding, "9811111222")
    3.times do
      post guest_requests_path(invite_token: token), params: { kind: "join", name: "Raj Sharma", note: "x" * 301 }
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).not_to include("Sharma family", "+91 98")
    end
    post guest_requests_path(invite_token: token), params: { kind: "number_change", household_id: 0, name: "Raj Sharma" }
    expect(response.body).not_to include("Sharma family")
    expect(GuestRequest.count).to eq(0)
  end

  it "tells a guest whose latest request was declined" do
    verify_unknown(wedding, "9811111222")
    create(:guest_request, wedding:, phone: "+919811111222", status: "declined")
    get guest_lookup_path(invite_token: token)
    expect(response.body).to include("The hosts could not approve this")
    create(:guest_request, wedding:, phone: "+919811111222")
    get guest_lookup_path(invite_token: token)
    expect(response.body).not_to include("could not approve")
  end

  context "with a real cache" do
    around do |example|
      original = Rails.cache
      Rails.cache = ActiveSupport::Cache::MemoryStore.new
      example.run
    ensure
      Rails.cache = original
    end

    it "allows 5 lookups an hour per number" do
      verify_unknown(wedding, "9811111222")
      5.times do
        post guest_lookup_path(invite_token: token), params: { name: "Raj Sharma" }
        expect(response.body).to include("Sharma family")
      end
      post guest_lookup_path(invite_token: token), params: { name: "Raj Sharma" }
      expect(response.body).to include(I18n.t("guest.lookups.too_many"))
      expect(response.body).not_to include("Sharma family")
    end
  end

  it "forgets the verified number after 30 minutes" do
    verify_unknown(wedding, "9811111222")
    travel(31.minutes) { get guest_lookup_path(invite_token: token) }
    expect(response).to redirect_to(new_guest_login_path(invite_token: token))
  end

  it "404s for a discarded wedding" do
    verify_unknown(wedding, "9811111222")
    wedding.update!(discarded_at: Time.current)
    get guest_lookup_path(invite_token: token)
    expect(response).to have_http_status(:not_found)
  end
end

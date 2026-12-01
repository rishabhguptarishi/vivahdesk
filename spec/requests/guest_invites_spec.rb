require "rails_helper"

RSpec.describe "Public invite page", type: :request do
  let(:wedding) { create(:wedding, title: "Asha & Ravi") }
  let!(:sangeet) { create(:event, wedding:, name: "Sangeet", venue_name: "Rose Hall") }
  let!(:hidden) { create(:event, wedding:, name: "Secret Brunch", visible_to_guests: false) }
  let!(:household) { create(:household, wedding:, name: "Sharma family").tap { |h| create(:guest, household: h, name: "Raj", phone: "+919876543210") } }

  it "shows public details only, with private headers" do
    get guest_invite_path(invite_token: wedding.invite_token)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Asha &amp; Ravi", "Sangeet", "Rose Hall", "Reply / update my family")
    expect(response.body).not_to include("Secret Brunch", "Sharma family", "Raj", "98765")
    expect(response.headers["X-Robots-Tag"]).to eq("noindex, nofollow")
    expect(response.headers["Referrer-Policy"]).to eq("no-referrer")
  end

  it "links the reply button to the login page" do
    get guest_invite_path(invite_token: wedding.invite_token)
    expect(response.body).to include(new_guest_login_path(invite_token: wedding.invite_token))
    get new_guest_login_path(invite_token: wedding.invite_token)
    expect(response).to have_http_status(:ok)
    expect(response.headers["X-Robots-Tag"]).to eq("noindex, nofollow")
  end

  it "serves the visible events as a calendar file" do
    get guest_invite_calendar_path(invite_token: wedding.invite_token)
    expect(response.media_type).to eq("text/calendar")
    expect(response.body).to include("Sangeet")
    expect(response.body).not_to include("Secret Brunch")
  end

  it "returns the same neutral 404 for an unknown token or a deleted wedding" do
    get guest_invite_path(invite_token: "nope")
    expect(response).to have_http_status(:not_found)
    baseline = response.body
    expect(response.headers["X-Robots-Tag"]).to eq("noindex, nofollow")
    wedding.soft_delete!
    get guest_invite_path(invite_token: wedding.invite_token)
    expect(response).to have_http_status(:not_found)
    expect(response.body).to eq(baseline)
    get new_guest_login_path(invite_token: wedding.invite_token)
    expect(response).to have_http_status(:not_found)
  end

  it "renders in Hindi with ?locale=hi" do
    get guest_invite_path(invite_token: wedding.invite_token, locale: "hi")
    expect(response.body).to include('lang="hi"')
  end

  it "uses the wedding's default language otherwise" do
    wedding.update!(default_locale: "hi")
    get guest_invite_path(invite_token: wedding.invite_token)
    expect(response.body).to include('lang="hi"')
  end
end

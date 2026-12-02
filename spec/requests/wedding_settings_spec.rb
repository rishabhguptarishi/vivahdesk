require "rails_helper"

RSpec.describe "Wedding settings", type: :request do
  let(:user) { create(:user) }
  let(:wedding) { create(:wedding) }

  before { create(:membership, user: user, wedding: wedding, role: "organizer") }

  it "lets an organizer edit the WhatsApp template" do
    sign_in(user)
    get edit_wedding_path(wedding)
    expect(response.body).to include("{wedding}", "{link}")
    expect(response.body).not_to include("{household}")

    patch wedding_path(wedding), params: { wedding: { whatsapp_template: "Join {wedding} {link}" } }
    expect(response).to redirect_to(wedding_path(wedding))
    expect(wedding.reload.whatsapp_template).to eq("Join {wedding} {link}")
  end

  it "saves the wedding address and shows it on the wedding page" do
    sign_in(user)
    patch wedding_path(wedding), params: { wedding: { address: "Rambagh Palace, Jaipur", place_id: "ChIJr" } }
    expect(wedding.reload).to have_attributes(address: "Rambagh Palace, Jaipur", place_id: "ChIJr")
    get wedding_path(wedding)
    expect(response.body).to include("Rambagh Palace, Jaipur")
  end

  it "saves the address when creating a wedding" do
    sign_in(create(:user))
    post weddings_path, params: { wedding: { title: "Asha & Ravi", starts_on: "2027-02-09", ends_on: "2027-02-10",
      time_zone: "Asia/Kolkata", default_locale: "en", address: "Rambagh Palace, Jaipur", place_id: "ChIJr" } }
    expect(Wedding.find_by(title: "Asha & Ravi")).to have_attributes(address: "Rambagh Palace, Jaipur", place_id: "ChIJr")
  end

  it "ignores unpermitted attributes such as the slug" do
    sign_in(user)
    slug = wedding.slug
    patch wedding_path(wedding), params: { wedding: { title: "New title", slug: "hijack" } }
    expect(wedding.reload.title).to eq("New title")
    expect(wedding.slug).to eq(slug)
  end

  it "re-renders on invalid input" do
    sign_in(user)
    patch wedding_path(wedding), params: { wedding: { title: "" } }
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "is a 404 for a non-member" do
    sign_in(create(:user))
    get edit_wedding_path(wedding)
    expect(response).to have_http_status(:not_found)
    patch wedding_path(wedding), params: { wedding: { whatsapp_template: "x" } }
    expect(response).to have_http_status(:not_found)
  end
end

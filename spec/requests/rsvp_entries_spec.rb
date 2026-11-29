require "rails_helper"

RSpec.describe "Weddings::RsvpEntries", type: :request do
  let(:user) { create(:user) }
  let(:wedding) { create(:wedding) }
  let(:household) { create(:household, wedding:) }

  it "returns 404 for a non-member" do
    sign_in(user)
    get edit_wedding_household_rsvp_path(wedding, household)
    expect(response).to have_http_status(:not_found)
  end

  it "returns 404 for another wedding's household in a member's wedding" do
    create(:membership, user:, wedding:)
    other = create(:household, wedding: create(:wedding))
    sign_in(user)

    get edit_wedding_household_rsvp_path(wedding, other)
    expect(response).to have_http_status(:not_found)
    patch wedding_household_rsvp_path(wedding, other), params: { answers: {} }
    expect(response).to have_http_status(:not_found)
  end

  it "redirects with 303 after saving" do
    create(:membership, user:, wedding:)
    sign_in(user)
    patch wedding_household_rsvp_path(wedding, household), params: { answers: {} }
    expect(response).to redirect_to(edit_wedding_household_rsvp_path(wedding, household))
    expect(response).to have_http_status(:see_other)
  end
end

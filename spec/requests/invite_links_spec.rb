require "rails_helper"

RSpec.describe "Invite links", type: :request do
  let(:wedding) { create(:wedding) }
  let(:owner) { create(:user) }
  let(:organizer) { create(:user) }

  before do
    create(:membership, user: owner, wedding:, role: "owner")
    create(:membership, user: organizer, wedding:, role: "organizer")
  end

  it "lets only owners regenerate the invite link" do
    sign_in(organizer)
    expect { post regenerate_invite_wedding_path(wedding) }.not_to(change { wedding.reload.invite_token })
    expect(response).to have_http_status(:forbidden)
    sign_in(owner)
    expect { post regenerate_invite_wedding_path(wedding) }.to(change { wedding.reload.invite_token })
    expect(response).to redirect_to(wedding_path(wedding))
  end

  it "does not touch a wedding the user does not belong to" do
    other = create(:wedding)
    sign_in(owner)
    expect { post regenerate_invite_wedding_path(other) }.not_to(change { other.reload.invite_token })
    expect(response).to have_http_status(:not_found)
  end

  it "shows the copy and WhatsApp buttons to organizers and the new-link button only to owners" do
    sign_in(organizer)
    get wedding_path(wedding)
    expect(response.body).to include("Copy invite link", "Share on WhatsApp", CGI.escapeHTML(wedding.invite_url))
    expect(response.body).not_to include("New invite link")
    sign_in(owner)
    get wedding_path(wedding)
    expect(response.body).to include("New invite link", "The old invite link will stop working.")
  end

  it "warns on the reply page when a family has no login numbers" do
    sign_in(organizer)
    household = create(:household, wedding:)
    create(:guest, household:, phone: nil)
    get edit_wedding_household_rsvp_path(wedding, household)
    expect(response.body).to include("This family has no login numbers")
    household.guests.first.update!(phone: "+919876543210")
    get edit_wedding_household_rsvp_path(wedding, household)
    expect(response.body).not_to include("This family has no login numbers")
  end
end

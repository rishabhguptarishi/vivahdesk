require "rails_helper"

RSpec.describe "Weddings::RsvpEntries", type: :request do
  let(:user) { create(:user, name: "Priya Organizer") }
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
    patch wedding_household_rsvp_path(wedding, other), params: { response: "declined" }
    expect(response).to have_http_status(:not_found)
    expect(other.reload.response).to eq("pending")
  end

  context "as a member" do
    before do
      create(:membership, user:, wedding:)
      sign_in(user)
    end

    it "records a phone-call answer after the deadline and redirects with 303" do
      wedding.update!(rsvp_deadline_on: Date.new(2020, 1, 1))
      patch wedding_household_rsvp_path(wedding, household),
            params: { response: "attending", travel: { arrival_on: "2027-02-10" }, members: { "0" => { name: "Meera" } } }

      expect(response).to redirect_to(edit_wedding_household_rsvp_path(wedding, household))
      expect(response).to have_http_status(:see_other)
      expect(household.reload.response).to eq("attending")
      expect(household.guests.find_by!(name: "Meera")).to have_attributes(added_by_guest: false, reviewed_at: be_present)
      expect(household.rsvp_changes.pluck(:actor_label).uniq).to eq([ "Priya Organizer" ])
    end

    it "keeps typed members when the submit fails" do
      patch wedding_household_rsvp_path(wedding, household), params: { response: "attending", members: { "0" => { name: "Meera", relation: "Cousin" } } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Meera", "Cousin")
      expect(household.guests.count).to eq(0)
    end

    it "saves a member rename for a declined household" do
      asha = create(:guest, household:, name: "Asha")
      household.update!(response: "declined")
      patch wedding_household_rsvp_path(wedding, household), params: { response: "declined", members: { "0" => { id: asha.id, name: "Asha Rao" } } }

      expect(response).to have_http_status(:see_other)
      expect(asha.reload.name).to eq("Asha Rao")
    end

    it "lets an organizer move the main contact" do
      asha = create(:guest, household:, name: "Asha")
      ravi = create(:guest, household:, name: "Ravi")
      patch wedding_household_rsvp_path(wedding, household), params: { response: "declined", main_contact_id: ravi.id }

      expect(ravi.reload.main_contact).to be(true)
      expect(asha.reload.main_contact).to be(false)
    end

    it "shows the change history with the new kinds" do
      create(:guest, household:, name: "Asha")
      patch wedding_household_rsvp_path(wedding, household),
            params: { response: "attending", travel: { arrival_on: "2027-02-10" }, members: { "0" => { name: "Meera" } } }
      get edit_wedding_household_rsvp_path(wedding, household)

      expect(response.body).to include("Answer changed: Pending to Attending", "Added Meera to the family", "Travel plan changed")
    end
  end
end

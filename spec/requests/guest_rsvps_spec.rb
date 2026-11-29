require "rails_helper"

RSpec.describe "Guest RSVP page", type: :request do
  let(:wedding) { create(:wedding, title: "Asha & Ravi") }
  let(:household) { create(:household, wedding:, name: "Sharma family") }
  let!(:sangeet) { create(:event, wedding:, name: "Sangeet", venue_name: "Rose Hall", map_url: "https://maps.example.com/rose", dress_code: "Pastel") }
  let!(:hidden) { create(:event, wedding:, name: "Secret Brunch", visible_to_guests: false) }
  let!(:asha) { create(:guest, household:, name: "Asha") }
  let(:travel) { { arrival_on: "2027-02-10", transport_mode: "train" } }

  it "routes a household to the same path as its guest link" do
    expect(guest_rsvp_path(token: household.token)).to eq(URI(household.guest_url).path)
  end

  it "shows the wedding's visible events and the family form" do
    get guest_rsvp_path(token: household.token)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Asha &amp; Ravi", "Sharma family", "Sangeet", "Rose Hall", "Pastel")
    expect(response.body).to include('href="https://maps.example.com/rose"')
    expect(response.body).to include("Will you attend?", "Asha", "Main contact", "Add another person")
    expect(response.body).not_to include("Secret Brunch")
  end

  it "omits the map link when there is no map url" do
    sangeet.update!(map_url: nil)
    get guest_rsvp_path(token: household.token)

    expect(response.body).not_to include("maps.example.com")
  end

  it "renders in Hindi" do
    household.update!(locale: "hi")
    get guest_rsvp_path(token: household.token)

    expect(response.body).to include('lang="hi"', "क्या आप आएँगे?")
  end

  it "returns a neutral 404 for unknown, discarded or archived-wedding tokens" do
    get guest_rsvp_path(token: "nope")
    expect(response).to have_http_status(:not_found)
    expect(response.body).not_to include("Asha")

    household.update!(discarded_at: Time.current)
    get guest_rsvp_path(token: household.token)
    expect(response).to have_http_status(:not_found)

    household.update!(discarded_at: nil)
    wedding.update!(discarded_at: Time.current)
    get guest_rsvp_path(token: household.token)
    expect(response).to have_http_status(:not_found)
  end

  it "records the family answer and redirects with a 303 to a confirmation" do
    patch guest_rsvp_path(token: household.token),
          params: { response: "attending", travel:, dietary_note: "No onion",
                    members: { "0" => { id: asha.id, name: "Asha" }, "1" => { name: "Meera", relation: "Cousin" } } }

    expect(response).to have_http_status(:see_other)
    expect(response).to redirect_to(guest_rsvp_path(token: household.token, done: 1))
    follow_redirect!
    expect(response.body).to include("Thank you", "Meera", "No onion")
    expect(household.reload).to have_attributes(response: "attending", dietary_note: "No onion")
    expect(household.guests.find_by!(name: "Meera")).to have_attributes(added_by_guest: true, relation: "Cousin")
  end

  it "keeps the chosen language across the save" do
    patch guest_rsvp_path(token: household.token, locale: "hi"), params: { response: "declined" }

    expect(response).to redirect_to(guest_rsvp_path(token: household.token, done: 1, locale: "hi"))
  end

  it "rejects an outlier arrival date and saves nothing" do
    patch guest_rsvp_path(token: household.token),
          params: { response: "attending", travel: { arrival_on: "0001-01-01" }, members: { "0" => { id: asha.id, name: "Asha" } } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("too far from the wedding dates")
    expect(household.reload.response).to eq("pending")
    expect(household.travel_plans).to be_empty
  end

  it "lets a family re-submit unchanged travel dates that later fell outside the window" do
    patch guest_rsvp_path(token: household.token), params: { response: "attending", travel:, members: { "0" => { id: asha.id, name: "Asha" } } }
    wedding.update_columns(starts_on: Date.new(2027, 6, 1), ends_on: Date.new(2027, 6, 3))

    patch guest_rsvp_path(token: household.token),
          params: { response: "attending", travel: travel.merge(station: "Pune"), members: { "0" => { id: asha.id, name: "Asha" } } }

    expect(response).to have_http_status(:see_other)
    expect(household.reload.family_travel_plan).to have_attributes(station: "Pune", arrival_on: Date.new(2027, 2, 10))
  end

  it "re-renders with the error when the arrival date is missing" do
    patch guest_rsvp_path(token: household.token), params: { response: "attending", members: { "0" => { name: "Meera" } } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("arrival date")
    expect(household.guests.count).to eq(1)
  end

  it "does not 500 on a blank needs_parking" do
    patch guest_rsvp_path(token: household.token), params: { response: "attending", travel: travel.merge(needs_parking: "") }
    expect(response).to have_http_status(:see_other)
    expect(household.reload.family_travel_plan.needs_parking).to be(false)
  end

  it "keeps what the guest typed when the submit fails" do
    patch guest_rsvp_path(token: household.token),
          params: { response: "attending", dietary_note: "No nuts",
                    members: { "0" => { id: asha.id, name: "Asha Edited" },
                               "1" => { name: "Meera", relation: "Cousin", travels_separately: "1", travel: { arrival_on: "2027-02-12", station: "Pune" } } } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Asha Edited", "Meera", "Cousin", "2027-02-12", "Pune", "No nuts")
    expect(household.guests.count).to eq(1)
    expect(asha.reload.name).to eq("Asha")
  end

  it "ignores unrelated params without logging them as unpermitted" do
    original = ActionController::Parameters.action_on_unpermitted_parameters
    ActionController::Parameters.action_on_unpermitted_parameters = :raise
    patch guest_rsvp_path(token: household.token), params: { response: "declined", utm_source: "x", token_x: "y" }
    expect(response).to have_http_status(:see_other)
  ensure
    ActionController::Parameters.action_on_unpermitted_parameters = original
  end

  it "never lets the form set who is main contact or reviewed" do
    patch guest_rsvp_path(token: household.token),
          params: { response: "attending", travel:, main_contact_id: "x",
                    members: { "0" => { name: "Meera", main_contact: "1", added_by_guest: "0", reviewed_at: "2027-01-01" } } }

    expect(household.guests.find_by!(name: "Meera")).to have_attributes(main_contact: false, added_by_guest: true, reviewed_at: nil)
  end

  context "after the deadline" do
    before do
      wedding.update!(rsvp_deadline_on: Date.yesterday)
      household.update!(response: "attending")
    end

    it "renders read-only with a contact-the-hosts message and no form" do
      get guest_rsvp_path(token: household.token)

      expect(response.body).to include("contact the hosts", "Yes, your family is coming.")
      expect(response.body).not_to include("<form")
    end

    it "refuses PATCH, renders the read-only page and changes nothing" do
      patch guest_rsvp_path(token: household.token), params: { response: "declined", members: { "0" => { name: "Meera" } } }

      expect(response).to have_http_status(:forbidden)
      expect(response.body).to include("contact the hosts")
      expect(household.reload.response).to eq("attending")
      expect(household.guests.count).to eq(1)
    end
  end

  it "uses the household locale unless the locale param overrides it" do
    household.update!(locale: "hi")
    get guest_rsvp_path(token: household.token)
    expect(response.body).to include('lang="hi"')

    get guest_rsvp_path(token: household.token, locale: "en")
    expect(response.body).to include('lang="en"')
  end

  it "tells a household that there is nothing to answer when no events are visible" do
    sangeet.update!(visible_to_guests: false)
    get guest_rsvp_path(token: household.token)

    expect(response.body).to include("nothing to answer yet")
    expect(response.body).not_to include("<form")
  end
end

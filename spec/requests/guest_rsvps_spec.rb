require "rails_helper"

RSpec.describe "Guest RSVP page", type: :request do
  let(:wedding) { create(:wedding, title: "Asha & Ravi") }
  let(:household) { create(:household, wedding:, name: "Sharma family", seats_allowed: 3) }
  let!(:sangeet) { create(:event, wedding:, name: "Sangeet", venue_name: "Rose Hall", map_url: "https://maps.example.com/rose", dress_code: "Pastel") }
  let!(:hidden) { create(:event, wedding:, name: "Secret Brunch", visible_to_guests: false) }
  let!(:asha) { create(:guest, household:, name: "Asha") }

  before do
    create(:event_invitation, household:, event: sangeet)
    create(:event_invitation, household:, event: hidden)
  end

  it "routes a household to the same path as its guest link" do
    expect(guest_rsvp_path(token: household.token)).to eq(URI(household.guest_url).path)
  end

  it "shows only the household's visible invited events" do
    get guest_rsvp_path(token: household.token)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Asha &amp; Ravi", "Sharma family", "Sangeet", "Rose Hall", "Pastel")
    expect(response.body).to include('href="https://maps.example.com/rose"')
    expect(response.body).not_to include("Secret Brunch")
  end

  it "omits the map link when there is no map url" do
    sangeet.update!(map_url: nil)
    get guest_rsvp_path(token: household.token)

    expect(response.body).not_to include("maps.example.com")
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

  it "records answers and redirects with a 303 to a confirmation summary" do
    patch guest_rsvp_path(token: household.token),
          params: { answers: { asha.id.to_s => { events: { sangeet.id.to_s => "attending" }, meal_preference: "veg" } } }

    expect(response).to have_http_status(:see_other)
    expect(response).to redirect_to(guest_rsvp_path(token: household.token, done: 1))
    follow_redirect!
    expect(response.body).to include("Thank you")
    expect(Rsvp.find_by!(guest: asha, event: sangeet).status).to eq("attending")
    expect(asha.reload.meal_preference).to eq("veg")
  end

  it "adds a plus-one and reports the seat limit for the rest" do
    patch guest_rsvp_path(token: household.token),
          params: { new_guests: { "0" => { name: "Meera" }, "1" => { name: "Kabir" }, "2" => { name: "Zoya" } } }
    follow_redirect!

    expect(household.guests.pluck(:name)).to contain_exactly("Asha", "Meera", "Kabir")
    expect(response.body).to match(/seat limit/i)
  end

  it "ignores answers for events the household is not invited to or that are hidden" do
    other = create(:event, wedding:)
    patch guest_rsvp_path(token: household.token),
          params: { answers: { asha.id.to_s => { events: { other.id.to_s => "attending", hidden.id.to_s => "attending" } } } }

    expect(Rsvp.where(status: "attending")).to be_empty
  end

  context "after the deadline" do
    before { wedding.update!(rsvp_deadline_on: Date.yesterday) }

    it "renders read-only with a contact-the-hosts message and no form" do
      get guest_rsvp_path(token: household.token)

      expect(response.body).to include("contact the hosts")
      expect(response.body).not_to include("<form")
    end

    it "refuses PATCH, renders the read-only page and changes nothing" do
      patch guest_rsvp_path(token: household.token),
            params: { answers: { asha.id.to_s => { events: { sangeet.id.to_s => "attending" } } },
                      new_guests: { "0" => { name: "Meera" } } }

      expect(response).to have_http_status(:forbidden)
      expect(response.body).to include("contact the hosts")
      expect(Rsvp.where(status: "attending")).to be_empty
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

  describe "friendly empty states" do
    it "tells a household with no guests there is nothing to answer yet" do
      empty = create(:household, wedding:)
      create(:event_invitation, household: empty, event: sangeet)
      get guest_rsvp_path(token: empty.token)

      expect(response.body).to include("nothing to answer yet")
      expect(response.body).not_to include("<form")
    end

    it "tells a household with only hidden events there is nothing to answer yet" do
      only_hidden = create(:household, wedding:)
      create(:event_invitation, household: only_hidden, event: hidden)
      create(:guest, household: only_hidden)
      get guest_rsvp_path(token: only_hidden.token)

      expect(response.body).to include("nothing to answer yet")
      expect(response.body).not_to include("Secret Brunch")
    end
  end
end

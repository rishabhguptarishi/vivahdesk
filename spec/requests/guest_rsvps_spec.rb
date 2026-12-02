require "rails_helper"

RSpec.describe "Guest RSVP page", type: :request do
  let(:wedding) { create(:wedding, title: "Asha & Ravi") }
  let(:household) { create(:household, wedding:, name: "Sharma family") }
  let!(:sangeet) { create(:event, wedding:, name: "Sangeet", venue_name: "Rose Hall", address: "Rose Garden, Jaipur", place_id: "ChIJabc", dress_code: "Pastel") }
  let!(:hidden) { create(:event, wedding:, name: "Secret Brunch", visible_to_guests: false) }
  let!(:asha) { create(:guest, household:, name: "Asha", phone: "+919876543210") }
  let(:travel) { { arrival_on: "2027-02-10", transport_mode: "train" } }

  before { guest_log_in(wedding, "9876543210") }

  context "without a session" do
    before { reset! }

    it "sends a visitor to the login page" do
      get guest_rsvp_path(invite_token: wedding.invite_token)
      expect(response).to redirect_to(new_guest_login_path(invite_token: wedding.invite_token))
    end

    it "does not accept an answer" do
      patch guest_rsvp_path(invite_token: wedding.invite_token), params: { response: "declined" }
      expect(response).to redirect_to(new_guest_login_path(invite_token: wedding.invite_token))
      expect(household.reload.response).to eq("pending")
    end

    it "no longer serves the old personal links" do
      get "/i/#{wedding.invite_token}"
      expect(response).to have_http_status(:not_found)
    end
  end

  context "with a session" do
    it "logs the guest out on the next request after an organizer removes their number, and drops their push subscriptions" do
      post guest_push_subscription_path(invite_token: wedding.invite_token),
           params: { endpoint: "https://fcm.googleapis.com/fcm/send/abc", keys: { p256dh: "p" * 87, auth: "a" * 22 } }.to_json,
           headers: { "CONTENT_TYPE" => "application/json" }
      expect(PushSubscription.count).to eq(1)

      asha.update!(phone: nil)
      get guest_rsvp_path(invite_token: wedding.invite_token)
      expect(response).to redirect_to(new_guest_login_path(invite_token: wedding.invite_token))
      expect(PushSubscription.count).to eq(0)
    end

    it "ends sessions of a discarded family" do
      household.discard!
      get guest_rsvp_path(invite_token: wedding.invite_token)
      expect(response).to redirect_to(new_guest_login_path(invite_token: wedding.invite_token))
    end

    it "rejects a session idle for 91 days and deletes it" do
      GuestSession.last.update_column(:last_seen_at, 91.days.ago)
      get guest_rsvp_path(invite_token: wedding.invite_token)
      expect(response).to redirect_to(new_guest_login_path(invite_token: wedding.invite_token))
      expect(GuestSession.count).to eq(0)
    end

    it "ignores a member phone sent in the reply form" do
      patch guest_rsvp_path(invite_token: wedding.invite_token),
            params: { response: "attending", travel:, members: [ { id: asha.id, name: "Asha", phone: "+919811111222" } ] }
      expect(asha.reload.phone).to eq("+919876543210")
    end

    it "does not show a phone field to the guest" do
      get guest_rsvp_path(invite_token: wedding.invite_token)
      expect(response.body).not_to include("members[0][phone]")
    end

    it "records changes as the family's masked number" do
      patch guest_rsvp_path(invite_token: wedding.invite_token), params: { response: "declined" }
      expect(RsvpChange.last.actor_label).to eq("family (+91 98•••••210)")
    end

    it "has a log out button" do
      get guest_rsvp_path(invite_token: wedding.invite_token)
      expect(response.body).to include("Log out", %(action="#{guest_login_path(invite_token: wedding.invite_token)}"))
    end

    it "links the public calendar file" do
      get guest_rsvp_path(invite_token: wedding.invite_token)
      expect(response.body).to include(guest_invite_calendar_path(invite_token: wedding.invite_token))
    end

    it "shows each visible event's menu grouped by course with diet tags" do
      create(:menu_item, event: sangeet, course: "desserts", name: "Gulab jamun", diet: "veg")
      create(:menu_item, event: sangeet, course: "starters", name: "Fish fry", diet: "non_veg")
      create(:menu_item, event: hidden, course: "mains", name: "Hidden dish")
      get guest_rsvp_path(invite_token: wedding.invite_token)

      expect(response.body).to include("Gulab jamun", "Fish fry", "Menu", "Non-vegetarian")
      expect(response.body.index("Starters")).to be < response.body.index("Desserts")
      expect(response.body).not_to include("Hidden dish")
    end

    it "shows no menu block for an event without items" do
      get guest_rsvp_path(invite_token: wedding.invite_token)
      expect(response.body).not_to include("Menu")
    end
  end

  it "shows the wedding's visible events and the family form" do
    get guest_rsvp_path(invite_token: wedding.invite_token)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Asha &amp; Ravi", "Sharma family", "Sangeet", "Rose Hall", "Pastel")
    map_link = Maps.url(address: "Rose Garden, Jaipur", place_id: "ChIJabc")
    expect(response.body).to include(%(href="#{ERB::Util.html_escape(map_link)}" rel="noopener noreferrer"))
    expect(response.body).to include("Will you attend?", "Asha", "Main contact", "Add another person")
    expect(response.body).not_to include("Secret Brunch")
  end

  it "omits the map link when the event has no address" do
    sangeet.update!(address: nil, place_id: nil)
    get guest_rsvp_path(invite_token: wedding.invite_token)

    expect(response.body).not_to include("google.com/maps")
  end

  it "renders in Hindi" do
    household.update!(locale: "hi")
    get guest_rsvp_path(invite_token: wedding.invite_token)

    expect(response.body).to include('lang="hi"', "क्या आप आएँगे?")
  end

  it "returns a neutral 404 for an unknown or deleted-wedding link" do
    get guest_rsvp_path(invite_token: "nope")
    expect(response).to have_http_status(:not_found)
    expect(response.body).not_to include("Asha")

    wedding.update!(discarded_at: Time.current)
    get guest_rsvp_path(invite_token: wedding.invite_token)
    expect(response).to have_http_status(:not_found)
  end

  it "records the family answer and redirects with a 303 to a confirmation" do
    patch guest_rsvp_path(invite_token: wedding.invite_token),
          params: { response: "attending", travel:, dietary_note: "No onion",
                    members: { "0" => { id: asha.id, name: "Asha" }, "1" => { name: "Meera", relation: "Cousin" } } }

    expect(response).to have_http_status(:see_other)
    expect(response).to redirect_to(guest_rsvp_path(invite_token: wedding.invite_token, done: 1))
    follow_redirect!
    expect(response.body).to include("Thank you", "Meera", "No onion")
    expect(household.reload).to have_attributes(response: "attending", dietary_note: "No onion")
    expect(household.guests.find_by!(name: "Meera")).to have_attributes(added_by_guest: true, relation: "Cousin")
  end

  it "keeps the chosen language across the save" do
    patch guest_rsvp_path(invite_token: wedding.invite_token, locale: "hi"), params: { response: "declined" }

    expect(response).to redirect_to(guest_rsvp_path(invite_token: wedding.invite_token, done: 1, locale: "hi"))
  end

  it "rejects an outlier arrival date and saves nothing" do
    patch guest_rsvp_path(invite_token: wedding.invite_token),
          params: { response: "attending", travel: { arrival_on: "0001-01-01" }, members: { "0" => { id: asha.id, name: "Asha" } } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("too far from the wedding dates")
    expect(household.reload.response).to eq("pending")
    expect(household.travel_plans).to be_empty
  end

  it "lets a family re-submit unchanged travel dates that later fell outside the window" do
    patch guest_rsvp_path(invite_token: wedding.invite_token), params: { response: "attending", travel:, members: { "0" => { id: asha.id, name: "Asha" } } }
    wedding.update_columns(starts_on: Date.new(2027, 6, 1), ends_on: Date.new(2027, 6, 3))

    patch guest_rsvp_path(invite_token: wedding.invite_token),
          params: { response: "attending", travel: travel.merge(station: "Pune"), members: { "0" => { id: asha.id, name: "Asha" } } }

    expect(response).to have_http_status(:see_other)
    expect(household.reload.family_travel_plan).to have_attributes(station: "Pune", arrival_on: Date.new(2027, 2, 10))
  end

  it "re-renders with the error when the arrival date is missing" do
    patch guest_rsvp_path(invite_token: wedding.invite_token), params: { response: "attending", members: { "0" => { name: "Meera" } } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("arrival date")
    expect(household.guests.count).to eq(1)
  end

  it "does not 500 on a blank needs_parking" do
    patch guest_rsvp_path(invite_token: wedding.invite_token), params: { response: "attending", travel: travel.merge(needs_parking: "") }
    expect(response).to have_http_status(:see_other)
    expect(household.reload.family_travel_plan.needs_parking).to be(false)
  end

  it "keeps what the guest typed when the submit fails" do
    patch guest_rsvp_path(invite_token: wedding.invite_token),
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
    patch guest_rsvp_path(invite_token: wedding.invite_token), params: { response: "declined", utm_source: "x", token_x: "y" }
    expect(response).to have_http_status(:see_other)
  ensure
    ActionController::Parameters.action_on_unpermitted_parameters = original
  end

  it "never lets the form set who is main contact or reviewed" do
    patch guest_rsvp_path(invite_token: wedding.invite_token),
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
      get guest_rsvp_path(invite_token: wedding.invite_token)

      expect(response.body).to include("contact the hosts", "Yes, your family is coming.")
      expect(response.body).not_to include("Save my answers")
    end

    it "refuses PATCH, renders the read-only page and changes nothing" do
      patch guest_rsvp_path(invite_token: wedding.invite_token), params: { response: "declined", members: { "0" => { name: "Meera" } } }

      expect(response).to have_http_status(:forbidden)
      expect(response.body).to include("contact the hosts")
      expect(household.reload.response).to eq("attending")
      expect(household.guests.count).to eq(1)
    end
  end

  it "uses the household locale unless the locale param overrides it" do
    household.update!(locale: "hi")
    get guest_rsvp_path(invite_token: wedding.invite_token)
    expect(response.body).to include('lang="hi"')

    get guest_rsvp_path(invite_token: wedding.invite_token, locale: "en")
    expect(response.body).to include('lang="en"')
  end

  it "tells a household that there is nothing to answer when no events are visible" do
    sangeet.update!(visible_to_guests: false)
    get guest_rsvp_path(invite_token: wedding.invite_token)

    expect(response.body).to include("nothing to answer yet")
    expect(response.body).not_to include("Save my answers")
  end

  context "with a member who holds a login number" do
    let!(:meera) { create(:guest, household:, name: "Meera", phone: "+919811111222", added_by_guest: true) }

    it "refuses removing them through the reply form and keeps the number" do
      patch guest_rsvp_path(invite_token: wedding.invite_token),
            params: { response: "attending", travel:, members: { "0" => { id: meera.id, name: "Meera", _destroy: "1" } } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Remove the number under Login numbers first")
      expect(meera.reload.phone).to eq("+919811111222")
      expect(RsvpChange.where(kind: "member_removed")).to be_empty
    end

    it "shows no Remove control for them, but does for an added member without a number" do
      create(:guest, household:, name: "Kabir", added_by_guest: true)
      get guest_rsvp_path(invite_token: wedding.invite_token)
      doc = Nokogiri::HTML(response.body)

      expect(doc.css("input[type=checkbox][name$='[_destroy]']").size).to eq(1)
    end
  end
end

require "rails_helper"

RSpec.describe "Events", type: :request do
  let(:wedding) { create(:wedding, time_zone: "Asia/Kolkata") }
  let(:user) { create(:user) }

  %w[owner organizer].each do |role|
    context "as #{role}" do
      before do
        create(:membership, user: user, wedding: wedding, role: role)
        sign_in(user)
      end

      it "creates an event, parsing times in the wedding zone" do
        expect {
          post wedding_events_path(wedding), params: { event: { name: "Sangeet", kind: "sangeet",
            starts_at: "2027-02-09T23:00", ends_at: "2027-02-10T01:00", venue_name: "Palace" } }
        }.to change(wedding.events, :count).by(1)
        event = wedding.events.last
        expect(response).to redirect_to(wedding_events_path(wedding))
        expect(event.starts_at).to eq(Time.utc(2027, 2, 9, 17, 30))
        expect(event.ends_at).to eq(Time.utc(2027, 2, 9, 19, 30))
        expect(event.visible_to_guests).to be(true)
      end

      it "starts a new event with the wedding address and no venue name" do
        wedding.update!(address: "Rambagh Palace, Jaipur", place_id: "ChIJr")
        get new_wedding_event_path(wedding)
        doc = Nokogiri::HTML(response.body)
        expect(doc.at_css("textarea[name='event[address]']").text.strip).to eq("Rambagh Palace, Jaipur")
        expect(doc.at_css("input[name='event[place_id]']")["value"]).to eq("ChIJr")
        expect(doc.at_css("input[name='event[venue_name]']")["value"]).to be_blank
      end

      it "flags events without a venue name" do
        create(:event, wedding: wedding, name: "Haldi", venue_name: "")
        create(:event, wedding: wedding, name: "Sangeet", venue_name: "Palace")
        get wedding_events_path(wedding)
        items = Nokogiri::HTML(response.body).css("li.card")
        expect(items.find { |i| i.at_css("span.font-semibold").text == "Haldi" }.text).to include("Venue needed")
        expect(items.find { |i| i.at_css("span.font-semibold").text == "Sangeet" }.text).not_to include("Venue needed")
      end

      it "re-renders on invalid input" do
        post wedding_events_path(wedding), params: { event: { name: "", starts_at: "" } }
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "updates and shows local time in the form" do
        event = create(:event, wedding: wedding, starts_at: Time.utc(2027, 2, 9, 17, 30))
        get edit_wedding_event_path(wedding, event)
        expect(response.body).to include("2027-02-09T23:00")
        patch wedding_event_path(wedding, event), params: { event: { name: "Renamed", starts_at: "2027-02-10T10:00" } }
        expect(event.reload).to have_attributes(name: "Renamed", starts_at: Time.utc(2027, 2, 10, 4, 30))
      end

      it "lets the organizer set how many minutes before the start guests are reminded" do
        event = create(:event, wedding: wedding)
        get edit_wedding_event_path(wedding, event)
        expect(response.body).to include("event[remind_minutes_before]")
        patch wedding_event_path(wedding, event), params: { event: { remind_minutes_before: "90" } }
        expect(event.reload.remind_minutes_before).to eq(90)
      end

      it "destroys" do
        event = create(:event, wedding: wedding)
        expect { delete wedding_event_path(wedding, event) }.to change(Event, :count).by(-1)
      end

      it "moves and duplicates" do
        a = create(:event, wedding: wedding, name: "A")
        b = create(:event, wedding: wedding, name: "B")
        post move_wedding_event_path(wedding, b), params: { position: 1 }
        expect(wedding.events.pluck(:id)).to eq([ b.id, a.id ])
        expect { post duplicate_wedding_event_path(wedding, a) }.to change(Event, :count).by(1)
        copy = wedding.events.find_by(name: "A (copy)")
        expect(copy.visible_to_guests).to be(false)
        expect(response).to redirect_to(edit_wedding_event_path(wedding, copy))
      end

      it "lists events and wedding page lists them in order" do
        create(:event, wedding: wedding, name: "Second one")
        get wedding_events_path(wedding)
        expect(response.body).to include("Second one")
        get wedding_path(wedding)
        expect(response.body).to include("Second one", wedding_events_path(wedding))
      end
    end
  end

  it "404s for another wedding's events" do
    create(:membership, user: user, wedding: wedding)
    other = create(:event)
    sign_in(user)
    get wedding_events_path(other.wedding)
    expect(response).to have_http_status(:not_found)
    get edit_wedding_event_path(wedding, other)
    expect(response).to have_http_status(:not_found)
    expect { delete wedding_event_path(wedding, other) }.not_to change(Event, :count)
    expect(response).to have_http_status(:not_found)
  end
end

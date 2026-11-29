require "rails_helper"

RSpec.describe "Guest add to calendar and menus", type: :request do
  let(:wedding) { create(:wedding, title: "Asha & Ravi", time_zone: "Asia/Kolkata") }
  let(:household) { create(:household, wedding:, name: "Secret Family") }
  let!(:sangeet) do
    create(:event, wedding:, name: "Sangeet", starts_at: Time.utc(2027, 2, 10, 13, 30), venue_name: "Palace, Jaipur")
  end
  let!(:hidden) { create(:event, wedding:, name: "Secret Brunch", visible_to_guests: false) }
  let!(:guest) { create(:guest, household:, name: "Hidden Guest") }

  describe "guest page" do
    it "shows each visible event's menu grouped by course in course order with diet tags" do
      create(:menu_item, event: sangeet, course: "desserts", name: "Gulab jamun", diet: "veg")
      create(:menu_item, event: sangeet, course: "starters", name: "Fish fry", diet: "non_veg")
      create(:menu_item, event: sangeet, course: "mains", name: "Dal", diet: "jain")
      create(:menu_item, event: hidden, course: "mains", name: "Hidden dish")
      get guest_rsvp_path(token: household.token)

      body = response.body
      expect(body).to include("Gulab jamun", "Fish fry", "Dal", "Menu", "Non-vegetarian", "Jain")
      expect(body.index("Starters")).to be < body.index("Mains")
      expect(body.index("Mains")).to be < body.index("Desserts")
      expect(body.index("Fish fry")).to be < body.index("Dal")
      expect(body).not_to include("Hidden dish")
    end

    it "translates course and diet labels" do
      create(:menu_item, event: sangeet, course: "breads", name: "Naan", diet: "vegan")
      get guest_rsvp_path(token: household.token, locale: "hi")

      expect(response.body).to include("Naan", I18n.t("menu_items.courses.breads", locale: :hi), I18n.t("menu_items.diets.vegan", locale: :hi))
    end

    it "shows no menu block for an event without items" do
      get guest_rsvp_path(token: household.token)
      expect(response.body).not_to include("Menu")
    end

    it "links a Google Calendar entry per visible event and the .ics download" do
      get guest_rsvp_path(token: household.token)

      expect(response.body).to include("Add to Google Calendar", "https://calendar.google.com/calendar/render?action=TEMPLATE")
      expect(response.body.scan("calendar.google.com").size).to eq(1)
      expect(response.body).to include("Add all events (.ics)", "/i/#{household.token}/calendar.ics")
    end
  end

  describe "GET /i/:token/calendar.ics" do
    it "downloads one calendar with only the visible events and no household data" do
      get "/i/#{household.token}/calendar.ics"

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/calendar")
      expect(response.headers["Content-Disposition"]).to eq(%(attachment; filename="#{wedding.slug}.ics"))
      expect(response.headers["X-Robots-Tag"]).to eq("noindex, nofollow")
      expect(response.headers["Referrer-Policy"]).to eq("no-referrer")
      body = response.body
      expect(body).to start_with("BEGIN:VCALENDAR\r\n")
      expect(body.scan("BEGIN:VEVENT").size).to eq(1)
      expect(body).to include("UID:event-#{sangeet.id}@", "DTSTART:20270210T133000Z")
      expect(body).not_to include("Secret Brunch", household.token, "Secret Family", "Hidden Guest")
    end

    it "returns the identical neutral 404 page and headers as the guest page for a bad token" do
      get guest_rsvp_path(token: "garbage")
      page_body = response.body
      get "/i/garbage/calendar.ics"

      expect(response).to have_http_status(:not_found)
      expect(response.body).to eq(page_body)
      expect(response.body).not_to include("Asha")
      expect(response.headers["X-Robots-Tag"]).to eq("noindex, nofollow")
      expect(response.headers["Referrer-Policy"]).to eq("no-referrer")
      expect(response.headers["Content-Disposition"]).to be_nil
    end

    it "404s for a discarded household or deleted wedding" do
      household.update!(discarded_at: Time.current)
      get "/i/#{household.token}/calendar.ics"
      expect(response).to have_http_status(:not_found)

      household.update!(discarded_at: nil)
      wedding.update_column(:discarded_at, Time.current)
      get "/i/#{household.token}/calendar.ics"
      expect(response).to have_http_status(:not_found)
    end

    context "with rate limiting" do
      around do |example|
        original = Rack::Attack.cache.store
        Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
        example.run
      ensure
        Rack::Attack.cache.store = original
      end

      it "counts the .ics path against the token and the IP throttles" do
        30.times { |i| get "/i/#{household.token}", env: { "REMOTE_ADDR" => "10.3.0.#{i + 1}" } }
        get "/i/#{household.token}/calendar.ics", env: { "REMOTE_ADDR" => "10.3.1.1" }
        expect(response).to have_http_status(:too_many_requests)
      end

      it "counts the .ics path toward the IP limit" do
        60.times { |i| get "/i/t#{i}/calendar.ics", env: { "REMOTE_ADDR" => "6.6.6.6" } }
        expect(response).to have_http_status(:not_found)
        get "/i/another/calendar.ics", env: { "REMOTE_ADDR" => "6.6.6.6" }
        expect(response).to have_http_status(:too_many_requests)
      end

      it "counts .ics downloads against the token's page counter" do
        29.times { |i| get "/i/#{household.token}/calendar.ics", env: { "REMOTE_ADDR" => "10.4.0.#{i + 1}" } }
        get "/i/#{household.token}", env: { "REMOTE_ADDR" => "10.4.1.1" }
        expect(response).to have_http_status(:ok)
        get "/i/#{household.token}", env: { "REMOTE_ADDR" => "10.4.1.2" }
        expect(response).to have_http_status(:too_many_requests)
      end
    end
  end
end

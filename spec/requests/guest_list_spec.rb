require "rails_helper"

RSpec.describe "Guest list", type: :request do
  let(:user) { create(:user) }
  let(:wedding) { create(:wedding) }
  let!(:sangeet) { create(:event, wedding: wedding, name: "Sangeet") }
  let!(:haldi) { create(:event, wedding: wedding, name: "Haldi") }

  before { create(:membership, user: user, wedding: wedding, role: "organizer") }

  def household(name, side: "bride", events: [ sangeet, haldi ], guests: [ "#{name} guest" ], **attrs)
    create(:household, wedding: wedding, name: name, side: side, **attrs).tap do |h|
      events.each { |e| create(:event_invitation, household: h, event: e) }
      guests.each { |g| create(:guest, household: h, name: g) }
    end
  end

  describe "index and filters" do
    before do
      sign_in(user)
      household("Sharma", side: "bride")
      household("Verma", side: "groom", events: [ sangeet ], link_shared_at: Time.current)
      household("Mehta", side: "both", guests: [ "Priya Mehta" ])
    end

    def names = response.body.scan(/data-household="([^"]+)"/).flatten

    it "lists all kept households, not discarded ones" do
      household("Gone").update!(discarded_at: Time.current)
      get wedding_households_path(wedding)
      expect(response).to have_http_status(:ok)
      expect(names).to eq(%w[Mehta Sharma Verma])
    end

    it "filters by side" do
      get wedding_households_path(wedding, side: "groom")
      expect(names).to eq(%w[Verma])
    end

    it "filters by the event a household is invited to" do
      get wedding_households_path(wedding, event_id: haldi.id)
      expect(names).to eq(%w[Mehta Sharma])
    end

    it "filters by rsvp status, optionally within an event" do
      guest = Guest.find_by!(name: "Sharma guest")
      Rsvps::Record.call(guest: guest, event: haldi, status: "attending", source: "organizer", actor: user)

      get wedding_households_path(wedding, status: "attending")
      expect(names).to eq(%w[Sharma])
      get wedding_households_path(wedding, status: "attending", event_id: sangeet.id)
      expect(names).to be_empty
      get wedding_households_path(wedding, status: "pending", event_id: sangeet.id)
      expect(names).to eq(%w[Mehta Sharma Verma])
    end

    it "filters by meal preference" do
      Guest.find_by!(name: "Verma guest").update!(meal_preference: "jain")
      get wedding_households_path(wedding, meal: "jain")
      expect(names).to eq(%w[Verma])
    end

    it "filters households whose link has not been shared" do
      get wedding_households_path(wedding, unshared: "1")
      expect(names).to eq(%w[Mehta Sharma])
    end

    it "searches household and guest names case-insensitively" do
      get wedding_households_path(wedding, q: "priya")
      expect(names).to eq(%w[Mehta])
      get wedding_households_path(wedding, q: "VERMA")
      expect(names).to eq(%w[Verma])
    end

    it "treats LIKE wildcards in the search literally" do
      get wedding_households_path(wedding, q: "%")
      expect(names).to be_empty
    end

    it "ignores unknown filter values" do
      get wedding_households_path(wedding, side: "x", status: "y", meal: "z", event_id: "999999", unshared: "maybe")
      expect(response).to have_http_status(:ok)
      expect(names).to eq(%w[Mehta Sharma Verma])
      get wedding_households_path(wedding, side: [ "a" ], q: { a: 1 })
      expect(response).to have_http_status(:ok)
    end

    it "does not grow the query count with the number of households" do
      count = lambda do
        n = 0
        counter = ->(*, payload) { n += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
        ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get wedding_households_path(wedding) }
        n
      end
      Household.destroy_all
      3.times { |i| household("A#{i}", guests: %w[x y]) }
      three = count.call
      7.times { |i| household("B#{i}", guests: %w[x y z]) }
      expect(count.call).to eq(three)
    end
  end

  describe "create and edit" do
    before { sign_in(user) }

    let(:params) do
      { household: { name: "Gupta family", side: "groom", phone: "9876543210", locale: "hi", seats_allowed: "",
                     event_ids: [ "", sangeet.id.to_s, haldi.id.to_s ],
                     guests_attributes: { "0" => { name: "Anil Gupta", age_group: "adult", meal_preference: "veg" },
                                          "1" => { name: "Meena Gupta", age_group: "adult", meal_preference: "" },
                                          "2" => { name: "", age_group: "adult" } } } }
    end

    it "creates a household with nested guests, invitations, a language and defaulted seats" do
      expect { post wedding_households_path(wedding), params: params }.to change(Household, :count).by(1)

      household = Household.last
      expect(response).to redirect_to(wedding_households_path(wedding))
      expect(household.locale).to eq("hi")
      expect(household.side).to eq("groom")
      expect(household.seats_allowed).to eq(2)
      expect(household.guests.order(:id).pluck(:name, :meal_preference)).to eq([ [ "Anil Gupta", "veg" ], [ "Meena Gupta", nil ] ])
      expect(household.events).to match_array([ sangeet, haldi ])
      expect(Rsvp.where(guest: household.guests).count).to eq(4)
    end

    it "invites to all events when no event list is sent" do
      params[:household].delete(:event_ids)
      post wedding_households_path(wedding), params: params
      expect(Household.last.events).to match_array([ sangeet, haldi ])
    end

    it "never takes the token, wedding, discarded_at or link_shared_at from params" do
      other = create(:wedding)
      params[:household].merge!(token: "attacker", wedding_id: other.id, discarded_at: Time.current.to_s, link_shared_at: Time.current.to_s)
      post wedding_households_path(wedding), params: params
      household = Household.last
      expect(household.token).not_to eq("attacker")
      expect(household.wedding).to eq(wedding)
      expect(household.discarded_at).to be_nil
      expect(household.link_shared_at).to be_nil
    end

    it "ignores event ids from another wedding" do
      foreign = create(:event)
      params[:household][:event_ids] = [ foreign.id.to_s, sangeet.id.to_s ]
      post wedding_households_path(wedding), params: params
      expect(Household.last.events).to eq([ sangeet ])
    end

    it "re-renders the form for invalid input" do
      params[:household][:name] = ""
      expect { post wedding_households_path(wedding), params: params }.not_to change(Household, :count)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "renders the new form with every event checked" do
      get new_wedding_household_path(wedding)
      expect(response.body.scan(/name="household\[event_ids\]\[\]"[^>]*checked/).size).to eq(2)
    end

    it "renders the edit form with the household's invitations checked" do
      existing = household("Sharma", events: [ sangeet ])
      get edit_wedding_household_path(wedding, existing)
      expect(response.body.scan(/name="household\[event_ids\]\[\]"[^>]*checked/).size).to eq(1)
      expect(response.body).to include("Sharma guest")
    end

    it "unchecking an event removes the invitation and its pending rsvp rows" do
      existing = household("Sharma")
      guest = existing.guests.first
      expect(Rsvp.where(guest: guest).count).to eq(2)

      patch wedding_household_path(wedding, existing),
            params: { household: { name: "Sharma", event_ids: [ "", sangeet.id.to_s ] } }

      expect(response).to redirect_to(wedding_households_path(wedding))
      expect(existing.reload.events).to eq([ sangeet ])
      expect(Rsvp.where(guest: guest).pluck(:event_id)).to eq([ sangeet.id ])
    end

    it "updates fields, edits and removes nested guests" do
      existing = household("Sharma", guests: %w[Raj Sita])
      raj, sita = existing.guests.order(:id).to_a

      patch wedding_household_path(wedding, existing), params: { household: {
        name: "Sharma family", locale: "hi", seats_allowed: "5",
        guests_attributes: { "0" => { id: raj.id, name: "Rajesh", _destroy: "0" }, "1" => { id: sita.id, _destroy: "1" } }
      } }

      existing.reload
      expect(existing.name).to eq("Sharma family")
      expect(existing.locale).to eq("hi")
      expect(existing.seats_allowed).to eq(5)
      expect(existing.guests.pluck(:name)).to eq([ "Rajesh" ])
      expect(Rsvp.where(guest_id: sita.id)).to be_empty
    end

    it "deletes a household with its guests and rsvp rows" do
      existing = household("Sharma")
      guest_id = existing.guests.first.id
      delete wedding_household_path(wedding, existing)
      expect(response).to redirect_to(wedding_households_path(wedding))
      expect(Household.exists?(existing.id)).to be(false)
      expect(Rsvp.where(guest_id: guest_id)).to be_empty
    end
  end

  describe "quick add" do
    before { sign_in(user) }

    it "creates households from pasted text" do
      expect {
        post quick_add_wedding_households_path(wedding), params: { text: "Sharma family\nRaj\nSita\n\nVerma\nAmit", side: "bride" }
      }.to change(Household, :count).by(2).and change(Guest, :count).by(3)
      expect(response).to redirect_to(wedding_households_path(wedding))
      expect(Household.pluck(:side).uniq).to eq([ "bride" ])
    end

    it "warns on empty text" do
      post quick_add_wedding_households_path(wedding), params: { text: "  ", side: "bride" }
      expect(response).to redirect_to(wedding_households_path(wedding))
      expect(flash[:alert]).to be_present
    end
  end

  describe "csv import" do
    before { sign_in(user) }

    let(:csv) { "household,guest,side,events\nSharma,Raj,bride,Sangeet\nVerma,Amit,groom,\n" }
    let(:upload) { Rack::Test::UploadedFile.new(StringIO.new(csv), "text/csv", original_filename: "guests.csv") }

    it "shows the form with a template link" do
      get new_wedding_import_path(wedding)
      expect(response.body).to include(template_wedding_exports_path(wedding))
    end

    it "previews parsed households and a confirm form carrying the csv" do
      post preview_wedding_imports_path(wedding), params: { file: upload }
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Sharma", "Verma", "name=\"csv\"")
      expect(Household.count).to eq(0)
    end

    it "previews errors with line numbers and no confirm form" do
      bad = Rack::Test::UploadedFile.new(StringIO.new("household,guest,side\nSharma,Raj,left\n"), "text/csv", original_filename: "g.csv")
      post preview_wedding_imports_path(wedding), params: { file: bad }
      expect(response.body).to include("Line 2")
      expect(response.body).not_to include("name=\"csv\"")
    end

    it "asks for a file when none is given" do
      post preview_wedding_imports_path(wedding)
      expect(response).to redirect_to(new_wedding_import_path(wedding))
    end

    it "commits the re-posted csv" do
      expect { post wedding_imports_path(wedding), params: { csv: csv } }.to change(Household, :count).by(2)
      expect(response).to redirect_to(wedding_households_path(wedding))
    end

    it "commits nothing when the re-posted csv has an error" do
      expect { post wedding_imports_path(wedding), params: { csv: csv + "Mehta,Priya,nowhere,\n" } }.not_to change(Household, :count)
      expect(response.body).to include("Line 4")
    end

    it "previews a Windows-1252 upload" do
      raw = "household,guest\nMüller,José\n".encode("Windows-1252")
      file = Rack::Test::UploadedFile.new(StringIO.new(raw), "text/csv", original_filename: "g.csv")
      post preview_wedding_imports_path(wedding), params: { file: file }
      expect(response.body).to include("Müller", "José")
    end
  end

  describe "csv export" do
    before { sign_in(user) }

    it "downloads the current filter as csv named after the wedding and date" do
      household("Sharma", side: "bride")
      household("Verma", side: "groom")

      get wedding_exports_path(wedding, side: "groom")

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/csv")
      expect(response.headers["Content-Disposition"]).to include("#{wedding.slug}-guests-")
      expect(response.body).to include("Verma")
      expect(response.body).not_to include("Sharma")
    end

    it "neutralises formula injection" do
      household("Sharma", guests: [ '=HYPERLINK("x")' ])
      get wedding_exports_path(wedding)
      expect(response.body).to include(%q('=HYPERLINK(""x"")))
      expect(response.body).not_to match(/,=HYPERLINK/)
    end

    it "serves the import template" do
      get template_wedding_exports_path(wedding)
      expect(response.media_type).to eq("text/csv")
      expect(response.body.delete_prefix("\uFEFF")).to start_with("household,guest,side")
    end
  end

  describe "tenancy" do
    let(:stranger) { create(:user) }
    let(:other_wedding) { create(:wedding) }
    let(:other_household) { create(:household, wedding: other_wedding) }

    it "404s for a non-member everywhere" do
      sign_in(stranger)
      existing = household("Sharma")
      [ wedding_households_path(wedding), new_wedding_household_path(wedding), edit_wedding_household_path(wedding, existing),
        new_wedding_import_path(wedding), wedding_exports_path(wedding), template_wedding_exports_path(wedding) ].each do |path|
        get path
        expect(response).to have_http_status(:not_found), path
      end
      post quick_add_wedding_households_path(wedding), params: { text: "A" }
      expect(response).to have_http_status(:not_found)
      post preview_wedding_imports_path(wedding)
      expect(response).to have_http_status(:not_found)
      post wedding_imports_path(wedding), params: { csv: "household,guest\nA,B\n" }
      expect(response).to have_http_status(:not_found)
      delete wedding_household_path(wedding, existing)
      expect(response).to have_http_status(:not_found)
      expect(Household.exists?(existing.id)).to be(true)
    end

    it "404s for another wedding's household id inside my wedding's URL" do
      sign_in(user)
      get edit_wedding_household_path(wedding, other_household)
      expect(response).to have_http_status(:not_found)
      patch wedding_household_path(wedding, other_household), params: { household: { name: "Hijacked" } }
      expect(response).to have_http_status(:not_found)
      delete wedding_household_path(wedding, other_household)
      expect(response).to have_http_status(:not_found)
      expect(other_household.reload.name).not_to eq("Hijacked")
    end

    it "404s when a guest id from another wedding's household is sent with _destroy" do
      sign_in(user)
      mine = household("Sharma")
      foreign = create(:guest, household: other_household, name: "Foreign")
      patch wedding_household_path(wedding, mine),
            params: { household: { name: "Sharma", guests_attributes: { "0" => { id: foreign.id, _destroy: "1" } } } }
      expect(response).to have_http_status(:not_found)
      expect(Guest.exists?(foreign.id)).to be(true)
    end

    it "404s for a discarded household" do
      sign_in(user)
      gone = household("Gone").tap { |h| h.update!(discarded_at: Time.current) }
      get edit_wedding_household_path(wedding, gone)
      expect(response).to have_http_status(:not_found)
    end
  end
end

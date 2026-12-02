require "rails_helper"

RSpec.describe "Guest list", type: :request do
  let(:user) { create(:user) }
  let(:wedding) { create(:wedding) }
  before { create(:membership, user: user, wedding: wedding, role: "organizer") }

  def household(name, side: "bride", guests: [ "#{name} guest" ], **attrs)
    create(:household, wedding: wedding, name: name, side: side, **attrs).tap do |h|
      guests.each { |g| create(:guest, household: h, name: g) }
    end
  end

  describe "index and filters" do
    before do
      sign_in(user)
      household("Sharma", side: "bride")
      household("Verma", side: "groom")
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

    it "filters by response" do
      Household.find_by!(name: "Sharma").update!(response: "attending")
      Household.find_by!(name: "Verma").update!(response: "declined")

      get wedding_households_path(wedding, response: "attending")
      expect(names).to eq(%w[Sharma])
      get wedding_households_path(wedding, response: "declined")
      expect(names).to eq(%w[Verma])
      get wedding_households_path(wedding, response: "pending")
      expect(names).to eq(%w[Mehta])
    end

    it "filters by the family arrival date" do
      create(:travel_plan, household: Household.find_by!(name: "Sharma"), arrival_on: Date.new(2027, 2, 10))
      create(:travel_plan, household: Household.find_by!(name: "Verma"), arrival_on: Date.new(2027, 2, 11))

      get wedding_households_path(wedding, arrival_on: "2027-02-10")
      expect(names).to eq(%w[Sharma])
    end

    it "filters households with members nobody has reviewed" do
      create(:guest, household: Household.find_by!(name: "Verma"), name: "Added", added_by_guest: true)
      create(:guest, household: Household.find_by!(name: "Mehta"), name: "Seen", added_by_guest: true, reviewed_at: Time.current)

      get wedding_households_path(wedding, has_new: "1")
      expect(names).to eq(%w[Verma])
    end

    it "combines filters" do
      Household.find_by!(name: "Sharma").update!(response: "attending")
      Household.find_by!(name: "Mehta").update!(response: "attending")
      get wedding_households_path(wedding, response: "attending", side: "bride")
      expect(names).to eq(%w[Sharma])
    end

    it "shows the response, people count, arrival date and a New badge" do
      sharma = Household.find_by!(name: "Sharma")
      sharma.update!(response: "attending")
      create(:travel_plan, household: sharma, arrival_on: Date.new(2027, 2, 10))
      create(:guest, household: sharma, name: "Added", added_by_guest: true)

      get wedding_households_path(wedding)
      row = response.body[/<li id="household_#{sharma.id}".*?<\/li>/m]
      expect(row).to include("Attending", "2 guests", "February 10, 2027", ">New<", review_wedding_household_path(wedding, sharma))
      expect(response.body.scan(">New<").size).to eq(1)
    end

    it "offers the invite link instead of per-family links" do
      get wedding_households_path(wedding)
      expect(response.body).to include("Copy invite link", "Share on WhatsApp", CGI.escapeHTML(wedding.invite_url))
      expect(response.body).not_to include("Mark shared", "Mark as shared", "/i/", "Not yet shared")
    end

    it "shows each family's login numbers count" do
      create(:guest, household: Household.find_by!(name: "Sharma"), phone: "+919876543210")
      get wedding_households_path(wedding)
      expect(response.body[/<li id="household_#{Household.find_by!(name: "Sharma").id}".*?<\/li>/m]).to include("1 login number")
      expect(response.body[/<li id="household_#{Household.find_by!(name: "Verma").id}".*?<\/li>/m]).to include("No login numbers")
    end

    it "has no households.token column" do
      expect(Household.column_names).not_to include("token", "link_shared_at")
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
      get wedding_households_path(wedding, side: "x", response: "y", arrival_on: "soon", has_new: "maybe")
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
      { household: { name: "Gupta family", side: "groom", phone: "9876543210", locale: "hi", notes: "Cousins",
                     guests_attributes: { "0" => { name: "Anil Gupta", age_group: "adult", relation: "Father", phone: "9123456780" },
                                          "1" => { name: "Meena Gupta", age_group: "adult", relation: "Mother" },
                                          "2" => { name: "", age_group: "adult" } } },
        main_contact: "1" }
    end

    it "creates a household with reviewed members, a language and a chosen main contact" do
      expect { post wedding_households_path(wedding), params: params }.to change(Household, :count).by(1)

      household = Household.last
      expect(response).to redirect_to(wedding_households_path(wedding))
      expect(household).to have_attributes(locale: "hi", side: "groom", response: "pending", notes: "Cousins")
      members = household.guests.order(:id)
      expect(members.pluck(:name, :relation, :phone)).to eq([ [ "Anil Gupta", "Father", "+919123456780" ], [ "Meena Gupta", "Mother", "+919876543210" ] ])
      expect(members.map(&:reviewed?)).to eq([ true, true ])
      expect(members.pluck(:main_contact)).to eq([ false, true ])
    end

    it "turns the family phone into a login number on the main contact, and the guest can log in with it" do
      post wedding_households_path(wedding), params: params
      household = Household.last

      expect(household.main_contact).to have_attributes(name: "Meena Gupta", phone: "+919876543210")
      expect(household.login_numbers).to include("+919876543210")
      reset!
      guest_log_in(wedding, "9876543210")
      expect(response).to redirect_to(guest_rsvp_path(invite_token: wedding.invite_token))
    end

    it "does not overwrite a main contact who already has a number" do
      params[:household][:guests_attributes]["1"][:phone] = "9000000001"
      post wedding_households_path(wedding), params: params
      expect(Household.last.login_numbers).to contain_exactly("+919123456780", "+919000000001")
    end

    it "copies the family phone onto the main contact of an existing family on update" do
      household = household("Rao", guests: [])
      main = create(:guest, household:, name: "Rao Sr", main_contact: true)
      patch wedding_household_path(wedding, household),
            params: { household: { name: "Rao", side: "both", phone: "9811111222", guests_attributes: { "0" => { id: main.id, name: "Rao Sr" } } } }
      expect(main.reload.phone).to eq("+919811111222")
    end

    it "does not put back a number the organizer removed when another field is edited" do
      household = household("Rao", guests: [])
      household.update_columns(phone: "+919811111222")
      main = create(:guest, household:, name: "Rao Sr", main_contact: true)
      patch wedding_household_path(wedding, household),
            params: { household: { name: "Rao family", side: "both", phone: "+91 98111 11222",
                                   guests_attributes: { "0" => { id: main.id, name: "Rao Sr" } } } }
      expect(response).to redirect_to(wedding_households_path(wedding))
      expect(household.reload.name).to eq("Rao family")
      expect(main.reload.phone).to be_nil
    end

    it "saves an unrelated edit when the family phone is an old duplicate of another family's number" do
      create(:guest, household: household("Other"), name: "Mohan", phone: "+919811111222")
      household = household("Rao", guests: [])
      household.update_columns(phone: "+919811111222")
      main = create(:guest, household:, name: "Rao Sr", main_contact: true)
      patch wedding_household_path(wedding, household),
            params: { household: { name: "Rao", side: "both", phone: "+919811111222", notes: "Late arrival",
                                   guests_attributes: { "0" => { id: main.id, name: "Rao Sr" } } } }
      expect(response).to redirect_to(wedding_households_path(wedding))
      expect(household.reload.notes).to eq("Late arrival")
      expect(main.reload.phone).to be_nil
    end

    it "shows the conflict when the family phone is already another family's login number" do
      create(:guest, household: household("Other"), name: "Mohan", phone: "+919876543210")
      expect { post wedding_households_path(wedding), params: params }.not_to change(Household, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Mohan")
    end

    it "makes the first member the main contact when none is chosen" do
      params.delete(:main_contact)
      post wedding_households_path(wedding), params: params
      expect(Household.last.main_contact.name).to eq("Anil Gupta")
    end

    it "never takes the wedding or discarded_at from params" do
      other = create(:wedding)
      params[:household].merge!(wedding_id: other.id, discarded_at: Time.current.to_s)
      post wedding_households_path(wedding), params: params
      household = Household.last
      expect(household.wedding).to eq(wedding)
      expect(household.discarded_at).to be_nil
    end

    it "does not take the response from the household form" do
      params[:household][:response] = "attending"
      post wedding_households_path(wedding), params: params
      expect(Household.last.response).to eq("pending")
    end

    it "re-renders the form for invalid input" do
      params[:household][:name] = ""
      expect { post wedding_households_path(wedding), params: params }.not_to change(Household, :count)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "renders the forms without seats or event checkboxes" do
      get new_wedding_household_path(wedding)
      expect(response.body).not_to include("seats_allowed", "event_ids")
      expect(response.body).to include("main_contact", "household[guests_attributes][0][relation]")
    end

    it "renders the edit form with the household's members" do
      existing = household("Sharma")
      get edit_wedding_household_path(wedding, existing)
      expect(response.body).to include("Sharma guest")
    end

    it "updates fields, edits and removes members and moves the main contact" do
      existing = household("Sharma", guests: %w[Raj Sita Om])
      raj, sita, om = existing.guests.order(:id).to_a

      patch wedding_household_path(wedding, existing), params: { household: {
        name: "Sharma family", locale: "hi",
        guests_attributes: { "0" => { id: raj.id, name: "Rajesh", relation: "Uncle", _destroy: "0" },
                             "1" => { id: sita.id, _destroy: "1" }, "2" => { id: om.id, _destroy: "0" } }
      }, main_contact: "2" }

      existing.reload
      expect(existing).to have_attributes(name: "Sharma family", locale: "hi")
      expect(existing.guests.order(:id).pluck(:name, :relation, :main_contact)).to eq([ [ "Rajesh", "Uncle", false ], [ "Om", nil, true ] ])
    end

    it "never removes the main contact" do
      existing = household("Sharma", guests: %w[Raj Sita])
      raj = existing.guests.order(:id).first
      patch wedding_household_path(wedding, existing),
            params: { household: { name: "Sharma", guests_attributes: { "0" => { id: raj.id, _destroy: "1" } } } }
      expect(Guest.exists?(raj.id)).to be(true)
    end

    it "deletes a household with its members" do
      existing = household("Sharma")
      guest_id = existing.guests.first.id
      delete wedding_household_path(wedding, existing)
      expect(response).to redirect_to(wedding_households_path(wedding))
      expect(Household.exists?(existing.id)).to be(false)
      expect(Guest.exists?(guest_id)).to be(false)
    end
  end

  describe "marking new members reviewed" do
    let(:sharma) { household("Sharma") }
    let!(:added) { create(:guest, household: sharma, name: "Added", added_by_guest: true) }

    it "marks the household's unreviewed members reviewed and clears the badge" do
      sign_in(user)
      freeze_time do
        post review_wedding_household_path(wedding, sharma)
        expect(added.reload.reviewed_at).to eq(Time.current)
      end
      expect(response).to redirect_to(wedding_households_path(wedding))
      get wedding_households_path(wedding)
      expect(response.body).not_to include(">New<")
    end

    it "leaves other households alone" do
      other = household("Verma")
      pending_member = create(:guest, household: other, name: "Also", added_by_guest: true)
      sign_in(user)
      post review_wedding_household_path(wedding, sharma)
      expect(pending_member.reload.reviewed_at).to be_nil
    end

    it "404s for another wedding's household and for a non-member" do
      foreign = create(:household, wedding: create(:wedding))
      theirs = create(:guest, household: foreign, added_by_guest: true)
      sign_in(user)
      post review_wedding_household_path(wedding, foreign)
      expect(response).to have_http_status(:not_found)
      expect(theirs.reload.reviewed_at).to be_nil

      sign_in(create(:user))
      post review_wedding_household_path(wedding, sharma)
      expect(response).to have_http_status(:not_found)
      expect(added.reload.reviewed_at).to be_nil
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
      expect(Household.pluck(:response).uniq).to eq([ "pending" ])
    end

    it "rolls back and names the line when a name is too long" do
      long = "x" * 101
      expect {
        post quick_add_wedding_households_path(wedding), params: { text: "Sharma family\nRaj\n\nVerma\n#{long}", side: "bride" }
      }.not_to change { [ Household.count, Guest.count ] }
      expect(response).to redirect_to(wedding_households_path(wedding))
      expect(flash[:alert]).to include(long)
    end

    it "warns on empty text" do
      post quick_add_wedding_households_path(wedding), params: { text: "  ", side: "bride" }
      expect(response).to redirect_to(wedding_households_path(wedding))
      expect(flash[:alert]).to be_present
    end
  end

  describe "crafted member parameters" do
    before { sign_in(user) }

    it "treats an array of members like the indexed form" do
      expect {
        post wedding_households_path(wedding), params: { household: { name: "Array family", side: "bride",
          guests_attributes: [ { name: "Raj", relation: "Father" }, { name: "Sita" } ] }, main_contact: "1" }
      }.to change(Household, :count).by(1).and change(Guest, :count).by(2)
      expect(Household.last.main_contact.name).to eq("Sita")
    end

    it "does not fail on an array of plain values" do
      post wedding_households_path(wedding), params: { household: { name: "Odd family", guests_attributes: [ "" ] } }
      expect(response.status).to be < 500
    end

    it "keeps the main contact when an array update tries to remove them" do
      household = create(:household, wedding:)
      main = create(:guest, household:)
      patch wedding_household_path(wedding, household),
            params: { household: { guests_attributes: [ { id: main.id, _destroy: "1" } ] } }
      expect(response.status).to be < 500
      expect(Guest.where(id: main.id)).to exist
    end
  end

  describe "csv import" do
    before { sign_in(user) }

    let(:csv) { "household,guest,relation,side,phone,age_group\nSharma,Raj,Father,bride,,adult\nVerma,Amit,,groom,,\n" }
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
      bad = Rack::Test::UploadedFile.new(StringIO.new("household,guest,relation,side\nSharma,Raj,,left\n"), "text/csv", original_filename: "g.csv")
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
      expect { post wedding_imports_path(wedding), params: { csv: csv + "Mehta,Priya,,nowhere,,\n" } }.not_to change(Household, :count)
      expect(response.body).to include("Line 4")
    end

    it "imports an old-format file with events and meal columns, ignoring them" do
      old = "household,guest,side,phone,age_group,meal,events\nSharma,Raj,bride,,adult,veg,Sangeet\n"
      expect { post wedding_imports_path(wedding), params: { csv: old } }.to change(Household, :count).by(1)
      expect(response).to redirect_to(wedding_households_path(wedding))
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

    it "honours the response filter" do
      household("Sharma").update!(response: "attending")
      household("Verma")
      get wedding_exports_path(wedding, response: "attending")
      expect(response.body).to include("Sharma")
      expect(response.body).not_to include("Verma")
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
      expect(response.body.delete_prefix("\uFEFF")).to start_with("household,guest,relation,side,phone,age_group")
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

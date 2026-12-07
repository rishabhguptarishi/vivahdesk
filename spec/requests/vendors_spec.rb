require "rails_helper"

RSpec.describe "Vendors", type: :request do
  let(:wedding) { create(:wedding) }
  let(:user) { create(:user) }
  let(:pdf) { fixture_file_upload(StringIO.new("%PDF-1.4"), "application/pdf") }

  def upload
    Rack::Test::UploadedFile.new(StringIO.new("%PDF-1.4 x"), "application/pdf", original_filename: "quote.pdf")
  end

  %w[owner organizer bride groom].each do |role|
    context "as #{role}" do
      before do
        create(:membership, user: user, wedding: wedding, role: role)
        sign_in(user)
      end

      it "creates a vendor with events and a file" do
        haldi = create(:event, wedding: wedding)
        expect {
          post wedding_vendors_path(wedding), params: { vendor: { name: "Royal Decor", category: "decor", side: "bride",
            agreed_rupees: "50000", event_ids: [ "", haldi.id.to_s ], files: [ upload ] } }
        }.to change(wedding.vendors, :count).by(1)
        vendor = wedding.vendors.last
        expect(response).to redirect_to(wedding_vendor_path(wedding, vendor))
        expect(vendor.events).to eq([ haldi ])
        expect(vendor.files.count).to eq(1)
        expect(vendor).to have_attributes(side: "bride", agreed_rupees: 50_000)
      end

      it "re-renders on invalid input" do
        post wedding_vendors_path(wedding), params: { vendor: { name: "", category: "decor" } }
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "edits a vendor and keeps its files" do
        vendor = create(:vendor, wedding: wedding)
        vendor.files.attach(io: StringIO.new("%PDF"), filename: "old.pdf", content_type: "application/pdf")
        get edit_wedding_vendor_path(wedding, vendor)
        expect(response).to have_http_status(:ok)
        patch wedding_vendor_path(wedding, vendor), params: { vendor: { name: "Renamed", status: "booked" } }
        expect(response).to redirect_to(wedding_vendor_path(wedding, vendor))
        expect(vendor.reload).to have_attributes(name: "Renamed", status: "booked")
        expect(vendor.files.count).to eq(1)
        patch wedding_vendor_path(wedding, vendor), params: { vendor: { files: [ upload ] } }
        expect(vendor.reload.files.count).to eq(2)
      end

      it "links each payment on the vendor page to its edit form" do
        vendor = create(:vendor, wedding: wedding)
        payment = create(:payment, wedding: wedding, vendor: vendor, paid_on: Date.new(2027, 1, 1))
        get wedding_vendor_path(wedding, vendor)
        expect(Nokogiri::HTML(response.body).at_css("a[href='#{edit_wedding_payment_path(wedding, payment)}']")).to be_present
      end

      it "deletes a vendor that has no payments" do
        vendor = create(:vendor, wedding: wedding)
        expect { delete wedding_vendor_path(wedding, vendor) }.to change(wedding.vendors, :count).by(-1)
        expect(response).to redirect_to(wedding_vendors_path(wedding))
      end

      it "refuses to delete a vendor with payments and says to mark it dropped" do
        vendor = create(:vendor, wedding: wedding)
        create(:payment, wedding: wedding, vendor: vendor)
        delete wedding_vendor_path(wedding, vendor)
        expect(response).to redirect_to(wedding_vendor_path(wedding, vendor))
        expect(flash[:alert]).to include("dropped")
        expect(Vendor.exists?(vendor.id)).to be(true)
      end
    end
  end

  context "as an organizer" do
    before do
      create(:membership, user: user, wedding: wedding, role: "organizer")
      sign_in(user)
    end

    it "groups the index by category and filters by status and side" do
      create(:vendor, wedding: wedding, name: "Cater One", category: "catering", status: "booked", side: "groom")
      create(:vendor, wedding: wedding, name: "Venue One", category: "venue", status: "considering", side: "bride")
      create(:vendor, wedding: wedding, name: "Venue Two", category: "venue", status: "booked", side: "bride")
      get wedding_vendors_path(wedding)
      doc = Nokogiri::HTML(response.body)
      expect(doc.css("section").map { |s| s["data-category"] }).to eq(%w[venue catering])
      get wedding_vendors_path(wedding, status: "booked")
      names = Nokogiri::HTML(response.body).css("li.card a.font-semibold").map(&:text)
      expect(names).to contain_exactly("Cater One", "Venue Two")
      get wedding_vendors_path(wedding, status: "booked", side: "bride")
      doc = Nokogiri::HTML(response.body)
      expect(doc.css("li.card a.font-semibold").map(&:text)).to eq([ "Venue Two" ])
      expect(doc.at_css("a[aria-current='true'][href*='side=bride']")).to be_present
      expect(doc.at_css("a[href*='side=groom']")["href"]).to include("status=booked")
    end

    it "builds filter links only from known values" do
      get wedding_vendors_path(wedding, status: "javascript:alert(1)", filter: "x", side: "bride")
      hrefs = Nokogiri::HTML(response.body).css("nav a").map { |a| a["href"] }
      expect(hrefs).to all(start_with(wedding_vendors_path(wedding)))
      expect(hrefs.join).not_to include("javascript", "filter=")
      expect(hrefs).to include(wedding_vendors_path(wedding), "#{wedding_vendors_path(wedding)}?side=groom")
    end

    it "uses the wedding's custom side labels on the list" do
      wedding.update!(bride_side_label: "Ladkiwale")
      create(:vendor, wedding: wedding, name: "Venue One", side: "bride")
      get wedding_vendors_path(wedding)
      doc = Nokogiri::HTML(response.body)
      expect(doc.at_css("li.card").text).to include("Ladkiwale")
      expect(doc.css("nav a").map(&:text)).to include("Ladkiwale")
    end

    it "shows agreed, paid and balance per vendor, with overpaid" do
      vendor = create(:vendor, wedding: wedding, name: "Decor Co", agreed_rupees: 50_000)
      create(:payment, wedding: wedding, vendor: vendor, amount_rupees: 60_000, paid_on: Date.new(2027, 1, 1))
      create(:payment, wedding: wedding, vendor: vendor, amount_rupees: 5_000)
      create(:vendor, wedding: wedding, name: "No Quote")
      get wedding_vendors_path(wedding)
      text = Nokogiri::HTML(response.body).css("li.card").map(&:text).join(" ")
      expect(text).to include("₹50,000", "₹60,000", "Overpaid ₹10,000", "—")
    end

    it "shows a vendor with its payments and an add-payment link" do
      vendor = create(:vendor, wedding: wedding)
      create(:payment, wedding: wedding, vendor: vendor, label: "Advance")
      get wedding_vendor_path(wedding, vendor)
      expect(response.body).to include("Advance", new_wedding_payment_path(wedding, vendor_id: vendor.id))
    end

    it "404s for a vendor of another wedding" do
      other = create(:vendor, wedding: create(:wedding))
      get wedding_vendor_path(wedding, other)
      expect(response).to have_http_status(:not_found)
    end

    it "ignores events of another wedding" do
      foreign = create(:event, wedding: create(:wedding))
      post wedding_vendors_path(wedding), params: { vendor: { name: "X", category: "decor", event_ids: [ foreign.id.to_s ] } }
      expect(wedding.vendors.last.events).to be_empty
    end

    it "links the hub to the vendors page" do
      get wedding_path(wedding)
      expect(response.body).to include(wedding_vendors_path(wedding))
    end
  end

  it "is not reachable signed out" do
    get wedding_vendors_path(wedding)
    expect(response).to redirect_to(new_session_path)
  end
end

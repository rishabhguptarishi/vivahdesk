require "rails_helper"

RSpec.describe "Budget", type: :request do
  let(:wedding) { create(:wedding, time_zone: "Asia/Kolkata") }
  let(:user) { create(:user) }

  %w[owner organizer bride groom].each do |role|
    context "as #{role}" do
      before do
        create(:membership, user: user, wedding: wedding, role: role)
        sign_in(user)
      end

      it "creates a line, updates it, and a blank planned removes it" do
        patch wedding_budget_path(wedding), params: { budget_line: { category: "decor", side: "both", planned_rupees: "300000" } }
        expect(response).to redirect_to(wedding_budget_path(wedding))
        expect(wedding.budget_lines.find_by(category: "decor")).to have_attributes(planned_rupees: 300_000, side: "both")
        patch wedding_budget_path(wedding), params: { budget_line: { category: "decor", side: "both", planned_rupees: "350000" } }
        expect(wedding.budget_lines.count).to eq(1)
        expect(wedding.budget_lines.first.planned_rupees).to eq(350_000)
        patch wedding_budget_path(wedding), params: { budget_line: { category: "decor", side: "both", planned_rupees: "" } }
        expect(wedding.budget_lines.count).to eq(0)
      end

      it "rejects an invalid amount with an alert" do
        patch wedding_budget_path(wedding), params: { budget_line: { category: "decor", side: "both", planned_rupees: "-5" } }
        expect(response).to redirect_to(wedding_budget_path(wedding))
        expect(flash[:alert]).to be_present
        expect(wedding.budget_lines.count).to eq(0)
      end

      it "rejects an unknown category" do
        patch wedding_budget_path(wedding), params: { budget_line: { category: "zzz", side: "both", planned_rupees: "5" } }
        expect(flash[:alert]).to be_present
        expect(wedding.budget_lines.count).to eq(0)
      end
    end
  end

  context "as an organizer" do
    before do
      create(:membership, user: user, wedding: wedding, role: "organizer")
      sign_in(user)
    end

    it "shows rows, totals and the over flag on category rows only" do
      create(:budget_line, wedding: wedding, category: "decor", side: "both", planned_rupees: 100_000)
      vendor = create(:vendor, wedding: wedding, category: "decor", status: "booked", agreed_rupees: 150_000)
      create(:payment, wedding: wedding, vendor: vendor, amount_rupees: 50_000, paid_on: Date.new(2027, 1, 1))
      get wedding_budget_path(wedding)
      doc = Nokogiri::HTML(response.body)
      row = doc.at_css("tr[data-category='decor']")
      expect(row.text).to include("₹1,00,000", "₹1,50,000", "₹50,000")
      expect(row["data-over"]).to eq("true")
      totals = doc.at_css("tr[data-totals]")
      expect(totals.text).to include("₹1,50,000")
      expect(totals["data-over"]).to be_nil
      expect(totals.text).not_to include(I18n.t("weddings.budgets.show.over"))
    end

    it "shows — for a category with no line" do
      create(:payment, wedding: wedding, category: "jewellery", amount_rupees: 5_000)
      get wedding_budget_path(wedding)
      row = Nokogiri::HTML(response.body).at_css("tr[data-category='jewellery']")
      expect(row.css("td")[1].text).to include("—")
    end

    it "filters by side" do
      create(:payment, wedding: wedding, category: "gifts", side: "bride", amount_rupees: 1_000)
      create(:payment, wedding: wedding, category: "travel", side: "groom", amount_rupees: 2_000)
      get wedding_budget_path(wedding, side: "bride")
      doc = Nokogiri::HTML(response.body)
      expect(doc.at_css("tr[data-category='gifts']")).to be_present
      expect(doc.at_css("tr[data-category='travel']").text).not_to include("₹2,000")
      expect(doc.at_css("input[name='budget_line[side]']")["value"]).to eq("bride")
    end

    it "lists payments due soon with a Mark paid button" do
      travel_to Time.utc(2027, 1, 10, 6, 0) do
        due = create(:payment, wedding: wedding, label: "Tent advance", due_on: Date.new(2027, 1, 15))
        create(:payment, wedding: wedding, label: "Far away", due_on: Date.new(2027, 6, 1))
        get wedding_budget_path(wedding)
        doc = Nokogiri::HTML(response.body)
        expect(doc.at_css("[data-due-soon]").text).to include("Tent advance")
        expect(doc.at_css("[data-due-soon]").text).not_to include("Far away")
        expect(doc.at_css("form[action='#{mark_paid_wedding_payment_path(wedding, due)}']")).to be_present
      end
    end

    it "shows a planned input for every category on a fresh wedding and setting one creates the line" do
      get wedding_budget_path(wedding)
      doc = Nokogiri::HTML(response.body)
      Planning::CATEGORIES.each do |category|
        expect(doc.at_css("tr[data-category='#{category}'] input[name='budget_line[planned_rupees]']")).to be_present
        expect(doc.at_css("tr[data-category='#{category}'] input[name='budget_line[category]']")["value"]).to eq(category)
      end
      patch wedding_budget_path(wedding), params: { budget_line: { category: "mehendi", side: "both", planned_rupees: "20000" } }
      expect(wedding.budget_lines.find_by(category: "mehendi").planned_rupees).to eq(20_000)
    end

    it "lists every payment without a vendor with an edit link, side filtered" do
      paid = create(:payment, wedding: wedding, label: "Paid ring", side: "bride", due_on: nil, paid_on: Date.new(2027, 1, 1))
      far = create(:payment, wedding: wedding, label: "Far necklace", side: "groom", due_on: Date.new(2027, 12, 1))
      create(:payment, wedding: wedding, vendor: create(:vendor, wedding: wedding), label: "Vendor one")
      get wedding_budget_path(wedding)
      doc = Nokogiri::HTML(response.body)
      list = doc.at_css("[data-loose-payments]")
      expect(list.text).to include("Paid ring", "Far necklace")
      expect(list.text).not_to include("Vendor one")
      expect(list.at_css("a[href='#{edit_wedding_payment_path(wedding, paid)}']")).to be_present
      expect(list.at_css("a[href='#{edit_wedding_payment_path(wedding, far)}']")).to be_present
      get wedding_budget_path(wedding, side: "groom")
      list = Nokogiri::HTML(response.body).at_css("[data-loose-payments]")
      expect(list.text).to include("Far necklace")
      expect(list.text).not_to include("Paid ring")
    end

    it "links to add a payment" do
      get wedding_budget_path(wedding)
      expect(Nokogiri::HTML(response.body).at_css("a[href='#{new_wedding_payment_path(wedding)}']")).to be_present
    end

    it "pre-fills the All view input with the shared line, not the total, so saving keeps the other sides" do
      create(:budget_line, wedding: wedding, category: "decor", side: "bride", planned_rupees: 50_000)
      create(:budget_line, wedding: wedding, category: "decor", side: "both", planned_rupees: 100_000)
      get wedding_budget_path(wedding)
      row = Nokogiri::HTML(response.body).at_css("tr[data-category='decor']")
      expect(row.at_css("span.font-medium").text).to eq("₹1,50,000")
      expect(row.at_css("input[name='budget_line[planned_rupees]']")["value"]).to eq("100000")
      expect(row.at_css("input[name='budget_line[planned_rupees]']")["aria-label"]).to eq(I18n.t("weddings.budgets.show.planned_for_shared", category: "Decor"))
      expect(row.text).to include(I18n.t("weddings.budgets.show.shared_amount"))
      patch wedding_budget_path(wedding), params: { budget_line: { category: "decor", side: "both", planned_rupees: "120000" } }
      expect(wedding.budget_lines.find_by(category: "decor", side: "bride").planned_rupees).to eq(50_000)
      expect(Planning::Budget.new(wedding.reload, side: nil).totals.planned).to eq(170_000)
    end

    it "pre-fills a side view input with that side's line" do
      create(:budget_line, wedding: wedding, category: "decor", side: "bride", planned_rupees: 50_000)
      create(:budget_line, wedding: wedding, category: "decor", side: "both", planned_rupees: 100_000)
      get wedding_budget_path(wedding, side: "bride")
      row = Nokogiri::HTML(response.body).at_css("tr[data-category='decor']")
      expect(row.at_css("input[name='budget_line[planned_rupees]']")["value"]).to eq("50000")
    end

    it "caps the planned input at the money maximum" do
      get wedding_budget_path(wedding)
      input = Nokogiri::HTML(response.body).at_css("input[name='budget_line[planned_rupees]']")
      expect(input["max"]).to eq(Planning::MAX_RUPEES.to_s)
      expect(input["min"]).to eq("1")
    end

    it "names the amount in an invalid-amount alert" do
      patch wedding_budget_path(wedding), params: { budget_line: { category: "decor", side: "both", planned_rupees: "-5" } }
      expect(flash[:alert]).to start_with(I18n.t("activerecord.attributes.budget_line.planned_rupees"))
    end

    it "uses the wedding's custom side labels on the filter" do
      wedding.update!(bride_side_label: "Ladkiwale")
      get wedding_budget_path(wedding)
      labels = Nokogiri::HTML(response.body).css("nav a").map(&:text)
      expect(labels).to include("Ladkiwale")
    end

    it "survives hostile query parameters" do
      get wedding_budget_path(wedding, side: "bride", controller: "x", action: "y")
      expect(response).to have_http_status(:ok)
      get wedding_vendors_path(wedding, side: "bride", controller: "x", status: "booked", action: "y")
      expect(response).to have_http_status(:ok)
    end
  end
end

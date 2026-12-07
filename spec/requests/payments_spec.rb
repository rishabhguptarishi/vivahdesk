require "rails_helper"

RSpec.describe "Payments", type: :request do
  let(:wedding) { create(:wedding, time_zone: "Asia/Kolkata") }
  let(:user) { create(:user) }

  %w[owner organizer bride groom].each do |role|
    context "as #{role}" do
      before do
        create(:membership, user: user, wedding: wedding, role: role)
        sign_in(user)
      end

      it "new with vendor_id pre-fills side and hides category" do
        vendor = create(:vendor, wedding: wedding, side: "groom", category: "decor")
        get new_wedding_payment_path(wedding, vendor_id: vendor.id)
        doc = Nokogiri::HTML(response.body)
        expect(doc.at_css("select[name='payment[side]'] option[selected]")["value"]).to eq("groom")
        expect(doc.at_css("select[name='payment[category]']")).to be_nil
        expect(doc.at_css("input[name='payment[vendor_id]']")["value"]).to eq(vendor.id.to_s)
      end

      it "shows the category for a payment with no vendor" do
        get new_wedding_payment_path(wedding)
        expect(Nokogiri::HTML(response.body).at_css("select[name='payment[category]']")).to be_present
      end

      it "404s for another wedding's vendor" do
        other = create(:vendor, wedding: create(:wedding))
        get new_wedding_payment_path(wedding, vendor_id: other.id)
        expect(response).to have_http_status(:not_found)
      end

      it "creates a payment with no vendor (jewellery) and goes to the budget" do
        expect {
          post wedding_payments_path(wedding), params: { payment: { label: "Necklace", category: "jewellery", side: "bride",
            amount_rupees: "80000", due_on: "2027-01-10" } }
        }.to change(wedding.payments, :count).by(1)
        expect(response).to redirect_to(wedding_budget_path(wedding))
        expect(wedding.payments.last).to have_attributes(category: "jewellery", side: "bride", vendor_id: nil)
      end

      it "redirects to the vendor after saving when there is one" do
        vendor = create(:vendor, wedding: wedding, category: "decor")
        post wedding_payments_path(wedding), params: { payment: { label: "Advance", vendor_id: vendor.id,
          amount_rupees: "5000", due_on: "2027-01-10" } }
        expect(response).to redirect_to(wedding_vendor_path(wedding, vendor))
        expect(wedding.payments.last.category).to eq("decor")
      end

      it "ignores another wedding's event and vendor" do
        other_event = create(:event, wedding: create(:wedding))
        post wedding_payments_path(wedding), params: { payment: { label: "X", category: "other", event_id: other_event.id,
          amount_rupees: "5000", due_on: "2027-01-10" } }
        expect(wedding.payments.last.event_id).to be_nil
        other_vendor = create(:vendor, wedding: create(:wedding))
        post wedding_payments_path(wedding), params: { payment: { label: "Y", vendor_id: other_vendor.id,
          amount_rupees: "5000", due_on: "2027-01-10" } }
        expect(response).to have_http_status(:not_found)
      end

      it "rejects a payment with neither date" do
        post wedding_payments_path(wedding), params: { payment: { label: "X", category: "other", amount_rupees: "5000" } }
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "edits, then deletes" do
        payment = create(:payment, wedding: wedding)
        get edit_wedding_payment_path(wedding, payment)
        expect(response).to have_http_status(:ok)
        patch wedding_payment_path(wedding, payment), params: { payment: { amount_rupees: "7000" } }
        expect(response).to redirect_to(wedding_budget_path(wedding))
        expect(payment.reload.amount_rupees).to eq(7000)
        expect { delete wedding_payment_path(wedding, payment) }.to change(wedding.payments, :count).by(-1)
        expect(response).to redirect_to(wedding_budget_path(wedding))
      end

      it "shows a delete button on edit, and deleting a vendor payment returns to the vendor" do
        vendor = create(:vendor, wedding: wedding)
        payment = create(:payment, wedding: wedding, vendor: vendor)
        get edit_wedding_payment_path(wedding, payment)
        form = Nokogiri::HTML(response.body).at_css("form[action='#{wedding_payment_path(wedding, payment)}'] input[name='_method'][value='delete']")
        expect(form).to be_present
        expect { delete wedding_payment_path(wedding, payment) }.to change(wedding.payments, :count).by(-1)
        expect(response).to redirect_to(wedding_vendor_path(wedding, vendor))
      end

      it "re-renders edit on invalid input" do
        payment = create(:payment, wedding: wedding)
        patch wedding_payment_path(wedding, payment), params: { payment: { amount_rupees: "0" } }
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "mark_paid sets paid_on to today in the wedding zone" do
        payment = create(:payment, wedding: wedding)
        travel_to Time.utc(2027, 1, 14, 20, 0) do
          post mark_paid_wedding_payment_path(wedding, payment)
        end
        expect(payment.reload.paid_on).to eq(Date.new(2027, 1, 15))
        expect(response).to redirect_to(wedding_budget_path(wedding))
      end

      it "mark_paid returns to the vendor page for a vendor payment" do
        vendor = create(:vendor, wedding: wedding)
        payment = create(:payment, wedding: wedding, vendor: vendor)
        post mark_paid_wedding_payment_path(wedding, payment)
        expect(response).to redirect_to(wedding_vendor_path(wedding, vendor))
      end
    end
  end

  it "404s another wedding's payment" do
    create(:membership, user: user, wedding: wedding, role: "owner")
    sign_in(user)
    other = create(:payment, wedding: create(:wedding))
    get edit_wedding_payment_path(wedding, other)
    expect(response).to have_http_status(:not_found)
  end

  context "on the form" do
    before do
      create(:membership, user: user, wedding: wedding, role: "organizer")
      sign_in(user)
    end

    it "caps the amount and uses the wedding's custom side labels" do
      wedding.update!(bride_side_label: "Ladkiwale")
      get new_wedding_payment_path(wedding)
      doc = Nokogiri::HTML(response.body)
      expect(doc.at_css("input[name='payment[amount_rupees]']")["max"]).to eq(Planning::MAX_RUPEES.to_s)
      expect(doc.at_css("input[name='payment[amount_rupees]']")["min"]).to eq("1")
      expect(doc.css("select[name='payment[side]'] option").map(&:text)).to include("Ladkiwale")
    end
  end
end

require "rails_helper"

RSpec.describe Payment do
  let(:wedding) { create(:wedding) }

  it "has a valid factory with defaults" do
    payment = create(:payment)
    expect(payment).to be_persisted
    expect(payment.side).to eq("both")
    expect(payment.paid_on).to be_nil
  end

  it "takes the vendor's category, ignoring what was given" do
    vendor = create(:vendor, category: "decor")
    payment = create(:payment, wedding: vendor.wedding, vendor:, category: "catering")
    expect(payment.category).to eq("decor")
  end

  it "moves its payments when the vendor's category changes" do
    vendor = create(:vendor, category: "decor")
    payment = create(:payment, wedding: vendor.wedding, vendor:)
    vendor.update!(category: "venue")
    expect(payment.reload.category).to eq("venue")
  end

  it "keeps a side different from its vendor's" do
    vendor = create(:vendor, side: "bride")
    payment = create(:payment, wedding: vendor.wedding, vendor:, side: "groom")
    expect(payment.reload.side).to eq("groom")
  end

  it "requires a label of at most 100 characters and a known category and side" do
    expect(build(:payment, wedding:, label: "")).not_to be_valid
    expect(build(:payment, wedding:, label: "a" * 101)).not_to be_valid
    expect(build(:payment, wedding:, category: "bogus")).not_to be_valid
    expect(build(:payment, wedding:, side: "bogus")).not_to be_valid
  end

  it "needs a due date or a paid date" do
    expect(build(:payment, wedding:, due_on: nil, paid_on: nil)).not_to be_valid
    expect(build(:payment, wedding:, due_on: nil, paid_on: Date.new(2027, 1, 3))).to be_valid
    expect(build(:payment, wedding:, due_on: Date.new(2027, 1, 3), paid_on: nil)).to be_valid
  end

  it "rejects an amount of 0 or above the maximum" do
    [ 0, -5, Planning::MAX_RUPEES + 1, nil, 1.5 ].each do |amount|
      expect(build(:payment, wedding:, amount_rupees: amount)).not_to be_valid
    end
    expect(build(:payment, wedding:, amount_rupees: Planning::MAX_RUPEES)).to be_valid
  end

  it "rejects a vendor or event from another wedding" do
    other = create(:wedding)
    expect(build(:payment, wedding:, vendor: create(:vendor, wedding: other))).not_to be_valid
    expect(build(:payment, wedding:, event: create(:event, wedding: other))).not_to be_valid
    expect(build(:payment, wedding:, event: create(:event, wedding:))).to be_valid
  end

  it "stops a vendor with payments from being deleted" do
    vendor = create(:vendor)
    create(:payment, wedding: vendor.wedding, vendor:)
    expect(vendor.destroy).to be(false)
    expect(vendor.errors[:base]).to be_present
  end

  it "keeps the payment with its event link cleared when the event is deleted" do
    event = create(:event, wedding:)
    payment = create(:payment, wedding:, event:)
    event.destroy!
    expect(payment.reload.event_id).to be_nil
  end

  it "splits paid from unpaid" do
    paid = create(:payment, wedding:, paid_on: Date.new(2027, 1, 3))
    unpaid = create(:payment, wedding:)
    expect(described_class.paid).to contain_exactly(paid)
    expect(described_class.unpaid).to contain_exactly(unpaid)
  end

  it "marks paid on the given date" do
    payment = create(:payment, wedding:)
    payment.mark_paid!(on: Date.new(2027, 1, 3))
    expect(payment.reload.paid_on).to eq(Date.new(2027, 1, 3))
  end
end

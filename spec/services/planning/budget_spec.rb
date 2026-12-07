require "rails_helper"

RSpec.describe Planning::Budget do
  let(:wedding) { create(:wedding) }
  let(:paid_day) { Date.new(2027, 1, 1) }

  def budget(side = nil) = described_class.new(wedding, side:)
  def row(category, side = nil) = budget(side).rows.find { it.category == category }

  def vendor(category, side, status, agreed)
    create(:vendor, wedding:, category:, side:, status:, agreed_rupees: agreed)
  end

  def pay(amount, side:, vendor: nil, category: "other", paid: true)
    create(:payment, wedding:, vendor:, category:, side:, amount_rupees: amount, paid_on: (paid_day if paid))
  end

  it "sums planned, committed and paid per category" do
    create(:budget_line, wedding:, category: "decor", side: "bride", planned_rupees: 300_000)
    decor = create(:vendor, wedding:, category: "decor", side: "bride", status: "booked", agreed_rupees: 340_000)
    create(:payment, wedding:, vendor: decor, amount_rupees: 100_000, paid_on: Date.new(2027, 1, 1))
    row = Planning::Budget.new(wedding).rows.find { _1.category == "decor" }
    expect([ row.planned, row.committed, row.paid ]).to eq([ 300_000, 340_000, 100_000 ])
    expect(row.over?).to be(true)
  end

  it "adds planned amounts of a category's lines on every side" do
    create(:budget_line, wedding:, category: "decor", side: "bride", planned_rupees: 300_000)
    create(:budget_line, wedding:, category: "decor", side: "groom", planned_rupees: 100_000)
    expect(row("decor").planned).to eq(400_000)
    expect(row("decor").over?).to be(false)
  end

  it "returns Integer amounts, remainders included" do
    vendor("venue", "both", "booked", 50_000)
    expect(row("venue").committed).to be_a(Integer)
    expect(row("venue").committed).to eq(50_000)
  end

  it "counts payments above the agreed amount" do
    v = vendor("venue", "both", "booked", 50_000)
    pay(40_000, side: "both", vendor: v)
    pay(20_000, side: "both", vendor: v, paid: false)
    expect([ row("venue").committed, row("venue").paid ]).to eq([ 60_000, 40_000 ])
  end

  it "counts a dropped vendor's advance but not its agreed amount" do
    v = vendor("photography", "both", "dropped", 80_000)
    pay(20_000, side: "both", vendor: v)
    expect([ row("photography").committed, row("photography").paid ]).to eq([ 20_000, 20_000 ])
  end

  it "ignores a considering vendor's agreed amount" do
    vendor("music", "both", "considering", 60_000)
    v = vendor("makeup", "both", "considering", 30_000)
    pay(5_000, side: "both", vendor: v, paid: false)
    expect(row("music")).to be_nil
    expect([ row("makeup").committed, row("makeup").paid ]).to eq([ 5_000, 0 ])
  end

  it "ignores a booked vendor with no agreed amount" do
    vendor("music", "both", "booked", nil)
    expect(budget.rows).to be_empty
  end

  it "counts payments with no vendor" do
    pay(45_000, side: "bride", category: "outfits", paid: false)
    expect([ row("outfits").committed, row("outfits").paid ]).to eq([ 45_000, 0 ])
  end

  it "puts the vendor remainder on the vendor's side and each payment on its own side" do
    v = create(:vendor, wedding:, category: "decor", side: "bride", status: "booked", agreed_rupees: 200_000)
    create(:payment, wedding:, vendor: v, side: "groom", amount_rupees: 100_000, paid_on: Date.new(2027, 1, 1))
    expect(Planning::Budget.new(wedding, side: "bride").totals.committed).to eq(100_000)
    expect(Planning::Budget.new(wedding, side: "groom").totals.committed).to eq(100_000)
    expect(Planning::Budget.new(wedding, side: "groom").totals.paid).to eq(100_000)
    expect(Planning::Budget.new(wedding, side: "bride").totals.paid).to eq(0)
    expect(Planning::Budget.new(wedding, side: "both").totals.committed).to eq(0)
  end

  describe "a mixed wedding" do
    before do
      create(:budget_line, wedding:, category: "decor", side: "bride", planned_rupees: 300_000)
      create(:budget_line, wedding:, category: "decor", side: "groom", planned_rupees: 150_000)
      create(:budget_line, wedding:, category: "catering", side: "both", planned_rupees: 500_000)
      create(:budget_line, wedding:, category: "venue", side: "groom", planned_rupees: 200_000)
      create(:budget_line, wedding:, category: "gifts", side: "bride", planned_rupees: 10_000)

      # Booked bride decorator, half paid by the groom: remainder 70k on the bride's side.
      decor = vendor("decor", "bride", "booked", 200_000)
      pay(100_000, side: "groom", vendor: decor)
      pay(30_000, side: "bride", vendor: decor, paid: false)
      # Booked shared caterer, part paid by the bride: remainder 330k shared.
      catering = vendor("catering", "both", "booked", 400_000)
      pay(50_000, side: "both", vendor: catering)
      pay(20_000, side: "bride", vendor: catering)
      # Dropped groom photographer: only the advance counts.
      pay(20_000, side: "groom", vendor: vendor("photography", "groom", "dropped", 80_000))
      # Considering vendor: nothing counts.
      vendor("music", "bride", "considering", 60_000)
      # Booked groom venue overpaid on the shared side: no remainder.
      venue = vendor("venue", "groom", "booked", 100_000)
      pay(120_000, side: "both", vendor: venue, paid: false)
      # Booked vendor with no agreed amount: nothing.
      vendor("makeup", "bride", "booked", nil)
      # Payments with no vendor.
      pay(45_000, side: "bride", category: "outfits", paid: false)
      pay(90_000, side: "groom", category: "jewellery")

      # Another wedding's rows never count.
      other = create(:wedding)
      create(:budget_line, wedding: other, category: "decor", side: "bride", planned_rupees: 999_000)
      ov = create(:vendor, wedding: other, category: "decor", side: "bride", status: "booked", agreed_rupees: 999_000)
      create(:payment, wedding: other, vendor: ov, side: "groom", amount_rupees: 1_000, paid_on: paid_day)
    end

    def triple(r) = [ r.planned, r.committed, r.paid ]

    it "gives the expected totals for every filter" do
      expect(triple(budget.totals)).to eq([ 1_160_000, 875_000, 280_000 ])
      expect(triple(budget("bride").totals)).to eq([ 310_000, 165_000, 20_000 ])
      expect(triple(budget("groom").totals)).to eq([ 350_000, 210_000, 210_000 ])
      expect(triple(budget("both").totals)).to eq([ 500_000, 500_000, 50_000 ])
    end

    it "side totals add up" do
      all = budget.totals
      %i[planned committed paid].each do |field|
        sum = %w[bride groom both].sum { budget(it).totals.public_send(field) || 0 }
        expect(sum).to eq(all.public_send(field)), "#{field} by side adds to #{sum}, not #{all.public_send(field)}"
      end
    end

    it "side rows add up per category" do
      budget.rows.each do |all|
        %i[committed paid].each do |field|
          sum = %w[bride groom both].sum { row(all.category, it)&.public_send(field) || 0 }
          expect(sum).to eq(all.public_send(field))
        end
        planned = %w[bride groom both].filter_map { row(all.category, it)&.planned }
        expect(planned.sum).to eq(all.planned || 0)
      end
    end

    it "lists rows in category order, only those with a line, payment or remainder" do
      expect(budget.rows.map(&:category)).to eq(%w[venue catering decor photography outfits jewellery gifts])
      expect(triple(row("decor"))).to eq([ 450_000, 200_000, 100_000 ])
      expect(triple(row("venue"))).to eq([ 200_000, 120_000, 0 ])
      expect(triple(row("catering"))).to eq([ 500_000, 400_000, 70_000 ])
      expect(triple(row("gifts"))).to eq([ 10_000, 0, 0 ])
      expect(budget("both").rows.map(&:category)).to eq(%w[venue catering])
    end

    it "filters a row to its own side" do
      expect(triple(row("decor", "bride"))).to eq([ 300_000, 100_000, 0 ])
      expect(triple(row("decor", "groom"))).to eq([ 150_000, 100_000, 100_000 ])
      expect(row("decor", "both")).to be_nil
    end
  end

  it "shows planned as nil and never over without a line" do
    pay(45_000, side: "bride", category: "outfits")
    r = row("outfits")
    expect(r.planned).to be_nil
    expect(r.over?).to be(false)
    expect(budget.totals.planned).to be_nil
    expect(budget.totals.over?).to be(false)
  end

  it "is not over when committed equals planned" do
    create(:budget_line, wedding:, category: "decor", side: "both", planned_rupees: 50_000)
    pay(50_000, side: "both", category: "decor")
    expect(row("decor").over?).to be(false)
  end

  it "has zero totals for an empty wedding" do
    expect(budget.rows).to eq([])
    expect([ budget.totals.category, budget.totals.planned, budget.totals.committed, budget.totals.paid ]).to eq([ nil, nil, 0, 0 ])
  end

  it "ignores other weddings' rows" do
    other = create(:wedding)
    create(:budget_line, wedding: other, category: "decor", planned_rupees: 300_000)
    ov = create(:vendor, wedding: other, category: "decor", status: "booked", agreed_rupees: 200_000)
    create(:payment, wedding: other, vendor: ov, amount_rupees: 10_000, paid_on: paid_day)
    create(:payment, wedding: other, category: "outfits", amount_rupees: 10_000, paid_on: paid_day)
    expect(budget.rows).to eq([])
    expect(budget.due_soon(today: paid_day)).to be_empty
  end

  it "rejects an unknown side" do
    expect { described_class.new(wedding, side: "bogus") }.to raise_error(ArgumentError)
  end

  it "lists unpaid payments due within 14 days or overdue, oldest first, filtered by side" do
    today = Date.new(2027, 1, 1)
    due = ->(on, side, paid_on: nil) { create(:payment, wedding:, side:, due_on: on, paid_on:) }
    edge = due.(today + 14, "bride")
    overdue = due.(today - 10, "bride")
    groom = due.(today + 3, "groom")
    on_day = due.(today, "both")
    due.(today + 15, "bride")
    due.(today + 2, "bride", paid_on: today)
    create(:payment, wedding: create(:wedding), due_on: today)

    expect(budget.due_soon(today:).to_a).to eq([ overdue, on_day, groom, edge ])
    expect(budget("bride").due_soon(today:).to_a).to eq([ overdue, edge ])
    expect(budget.due_soon(today:, within: 3).to_a).to eq([ overdue, on_day, groom ])
    expect(budget.due_soon(today:).first.association(:vendor)).to be_loaded
  end
end

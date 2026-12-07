require "rails_helper"

RSpec.describe BudgetLine do
  let(:wedding) { create(:wedding) }

  it "has a valid factory with side both by default" do
    line = create(:budget_line, wedding:)
    expect(line).to be_persisted
    expect(line.side).to eq("both")
  end

  it "requires a known category and side" do
    expect(build(:budget_line, wedding:, category: "bogus")).not_to be_valid
    expect(build(:budget_line, wedding:, category: nil)).not_to be_valid
    expect(build(:budget_line, wedding:, side: "bogus")).not_to be_valid
  end

  it "rejects a planned amount of 0 or above the maximum" do
    [ 0, -5, Planning::MAX_RUPEES + 1, nil, 1.5 ].each do |amount|
      expect(build(:budget_line, wedding:, planned_rupees: amount)).not_to be_valid
    end
    expect(build(:budget_line, wedding:, planned_rupees: Planning::MAX_RUPEES)).to be_valid
  end

  it "allows one line per category and side" do
    create(:budget_line, wedding:, category: "decor", side: "bride")
    expect(build(:budget_line, wedding:, category: "decor", side: "bride")).not_to be_valid
    expect(build(:budget_line, wedding:, category: "decor", side: "groom")).to be_valid
    expect(build(:budget_line, category: "decor", side: "bride")).to be_valid
  end

  it "enforces uniqueness, category, side and amount in the database" do
    savepoint = ->(&blk) { BudgetLine.transaction(requires_new: true, &blk) }
    create(:budget_line, wedding:, category: "decor", side: "bride")
    dup = build(:budget_line, wedding:, category: "decor", side: "bride")
    expect { savepoint.() { dup.save!(validate: false) } }.to raise_error(ActiveRecord::RecordNotUnique)
    line = create(:budget_line, wedding:)
    { planned_rupees: [ 0, "planned_rupees" ], category: [ "bogus", "category" ], side: [ "bogus", "side" ] }.each do |column, (value, check)|
      expect { savepoint.() { line.update_columns(column => value) } }
        .to raise_error(ActiveRecord::StatementInvalid, /budget_lines_#{check}_check/)
    end
  end

  it "is reachable from the wedding" do
    line = create(:budget_line, wedding:)
    expect(wedding.budget_lines).to eq([ line ])
  end
end

require "rails_helper"

RSpec.describe "Planning attribute labels" do
  LABELS = {
    BudgetLine => %i[category side planned_rupees],
    Payment => %i[label category side amount_rupees due_on paid_on vendor event notes],
    Vendor => %i[name category status side contact_name phone agreed_rupees notes files],
    ChecklistTask => %i[title due_on side assignee_name membership event vendor notes]
  }.freeze

  %i[en hi].each do |locale|
    it "has a #{locale} label for every attribute named in an error" do
      LABELS.each do |model, attributes|
        attributes.each do |attribute|
          key = "activerecord.attributes.#{model.model_name.i18n_key}.#{attribute}"
          expect(I18n.exists?(key, locale)).to be(true), "missing #{locale}.#{key}"
        end
      end
    end
  end

  it "names the amount in a budget line error" do
    line = BudgetLine.new(planned_rupees: -5)
    line.validate
    expect(line.errors.full_messages_for(:planned_rupees).first).to start_with("Planned amount (₹)")
  end
end

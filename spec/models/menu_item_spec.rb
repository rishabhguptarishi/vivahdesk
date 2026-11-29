require "rails_helper"

RSpec.describe MenuItem do
  let(:event) { create(:event) }

  it "requires a name of at most 100 characters" do
    expect(build(:menu_item, event:, name: "")).not_to be_valid
    expect(build(:menu_item, event:, name: "x" * 101)).not_to be_valid
    expect(build(:menu_item, event:, name: "x" * 100)).to be_valid
  end

  it "rejects an unknown course or diet" do
    expect(build(:menu_item, event:, course: "snacks")).not_to be_valid
    expect(build(:menu_item, event:, diet: "keto")).not_to be_valid
    MenuItem::COURSES.each { |course| expect(build(:menu_item, event:, course:)).to be_valid }
    MenuItem::DIETS.each { |diet| expect(build(:menu_item, event:, diet:)).to be_valid }
  end

  it "assigns max+1 positions per event" do
    a = create(:menu_item, event:)
    b = create(:menu_item, event:)
    other = create(:menu_item)
    expect([ a.position, b.position, other.position ]).to eq([ 1, 2, 1 ])
    expect(event.menu_items.pluck(:id)).to eq([ a.id, b.id ])
  end

  it "reorders without gaps and closes the gap when destroyed" do
    items = create_list(:menu_item, 3, event:)
    items[2].move_to(1)
    expect(event.menu_items.reload.map(&:id)).to eq([ items[2], items[0], items[1] ].map(&:id))
    event.menu_items.reload.first.destroy
    expect(event.menu_items.reload.pluck(:position)).to eq([ 1, 2 ])
  end

  it "is deleted with its event" do
    create(:menu_item, event:)
    expect { event.destroy }.to change(described_class, :count).by(-1)
  end
end

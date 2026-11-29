require "rails_helper"

RSpec.describe Headcount do
  let(:wedding) { create(:wedding) }

  def family(response:, side: "bride", members: [], **attrs)
    create(:household, wedding: wedding, response: response, side: side, **attrs).tap do |h|
      members.each { |age, extra| create(:guest, household: h, age_group: age, **(extra || {})) }
    end
  end

  def query_count
    count = 0
    counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
    count
  end

  before do
    family(response: "attending", side: "bride", members: [ [ "adult" ], [ "child" ], [ "infant" ] ])
    family(response: "declined", side: "groom", members: [ [ "adult" ], [ "adult" ] ])
    family(response: "pending", side: "both", members: [ [ "adult" ] ])
    family(response: "attending", side: "groom",
           members: [ [ "adult" ], [ "adult", { added_by_guest: true } ], [ "child", { added_by_guest: true, reviewed_at: Time.current } ] ])
  end

  it "counts exactly, people only in attending households" do
    expect(described_class.new(wedding).call.to_h).to eq(
      households_attending: 2, households_declined: 1, households_pending: 1,
      people: 6, adults: 3, children: 2, infants: 1,
      by_side: { bride: 3, groom: 3, both: 0 }, new_members: 1
    )
  end

  it "ignores discarded households and other weddings" do
    wedding.households.find_by(response: "declined").update!(discarded_at: Time.current)
    wedding.households.where(response: "attending").first.update!(discarded_at: Time.current)
    other = create(:wedding)
    oh = create(:household, wedding: other, response: "attending")
    create(:guest, household: oh)
    result = described_class.new(wedding).call
    expect(result).to have_attributes(households_attending: 1, households_declined: 0, households_pending: 1)
  end

  it "returns zeros for an empty wedding" do
    result = described_class.new(create(:wedding)).call
    expect(result.to_h.except(:by_side).values.uniq).to eq([ 0 ])
    expect(result.by_side).to eq(bride: 0, groom: 0, both: 0)
  end

  it "does not grow with the number of households" do
    service = -> { described_class.new(wedding).call }
    2.times { family(response: "attending", members: [ [ "adult" ], [ "child" ] ]) }
    small = query_count { service.call }
    7.times { family(response: "attending", members: [ [ "adult" ], [ "child" ] ]) }
    expect(query_count { service.call }).to eq(small)
    expect(small).to be <= 3
  end
end

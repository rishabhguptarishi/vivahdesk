require "rails_helper"

RSpec.describe Households::SubmitResponse, "concurrency" do
  self.use_transactional_tests = false

  let!(:wedding) { Wedding.create!(title: "Concurrent", starts_on: Date.new(2027, 2, 12), ends_on: Date.new(2027, 2, 14)) }
  let!(:household) { Household.create!(wedding:, name: "Sharma family") }

  before { household.guests.create!(name: "Asha") }

  after do
    RsvpChange.where(household_id: household.id).delete_all
    TravelPlan.where(household_id: household.id).delete_all
    Guest.where(household_id: household.id).delete_all
    Household.where(id: household.id).delete_all
    Wedding.where(id: wedding.id).delete_all
  end

  it "adds one member when two relatives submit the same new name at once" do
    params = { "response" => "attending", "travel" => { "arrival_on" => "2027-02-10" },
               "members" => [ { "name" => "Meera Shah" } ] }

    results = Array.new(2) do |i|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          described_class.call(household: Household.find(household.id), params: params.deep_dup.merge("members" => [ { "name" => i.zero? ? "Meera Shah" : "meera  shah" } ]),
                               source: :guest, actor: :guest_link)
        end
      end
    end.map(&:value)

    expect(results).to all(be_ok)
    expect(Guest.where(household_id: household.id).pluck(:name).map { |n| n.squish.downcase }.tally["meera shah"]).to eq(1)
    expect(RsvpChange.where(household_id: household.id, kind: "member_added").count).to eq(1)
  end
end

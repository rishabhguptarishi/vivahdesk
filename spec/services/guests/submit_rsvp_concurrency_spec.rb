require "rails_helper"

RSpec.describe Guests::SubmitRsvp, "under concurrency" do
  self.use_transactional_tests = false

  let!(:wedding) { create(:wedding) }
  let!(:household) { create(:household, wedding:, seats_allowed: 3) }
  let!(:event) { create(:event, wedding:) }

  before do
    create(:event_invitation, household:, event:)
    create(:guest, household:, name: "Asha")
    create(:guest, household:, name: "Ravi")
  end

  after do
    RsvpChange.where(wedding_id: wedding.id).delete_all
    Rsvp.where(event_id: event.id).delete_all
    household.guests.delete_all
    EventInvitation.where(household_id: household.id).delete_all
    household.delete
    event.delete
    wedding.delete
  end

  it "never exceeds the seat cap and never duplicates names" do
    start = Queue.new
    threads = 2.times.map do |i|
      Thread.new do
        start.pop
        ActiveRecord::Base.connection_pool.with_connection do
          described_class.call(
            household: Household.find(household.id), answers: {},
            new_guests: [ { "name" => "Plus #{i}A" }, { "name" => "Plus #{i}B" } ]
          )
        end
      end
    end
    2.times { start << true }
    threads.each(&:join)

    names = Guest.where(household_id: household.id).pluck(:name)
    expect(names.size).to eq(3)
    expect(names.map(&:downcase).uniq.size).to eq(3)
  end

  it "does not duplicate a name submitted by two relatives at once" do
    start = Queue.new
    threads = 2.times.map do
      Thread.new do
        start.pop
        ActiveRecord::Base.connection_pool.with_connection do
          described_class.call(household: Household.find(household.id), answers: {}, new_guests: [ { "name" => "Meera" } ])
        end
      end
    end
    2.times { start << true }
    threads.each(&:join)

    expect(Guest.where(household_id: household.id, name: "Meera").count).to eq(1)
  end
end

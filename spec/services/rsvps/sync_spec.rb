require "rails_helper"

RSpec.describe Rsvps::Sync do
  let(:household) { create(:household) }
  let(:wedding) { household.wedding }
  let!(:events) { create_list(:event, 3, wedding:) }

  before { events.each { |e| create(:event_invitation, household:, event: e) } }

  it "creates one pending row per guest and invited event" do
    create_list(:guest, 2, household:)
    expect(Rsvp.count).to eq(6)
    expect(Rsvp.pluck(:status).uniq).to eq([ "pending" ])
  end

  it "adds only the new guest's rows and keeps answers" do
    first = create(:guest, household:)
    first.rsvps.first.update!(status: "attending")
    expect { create(:guest, household:) }.to change(Rsvp, :count).by(3)
    expect(first.rsvps.first.reload.status).to eq("attending")
  end

  it "is idempotent" do
    create(:guest, household:)
    expect { described_class.call(household) }.not_to change(Rsvp, :count)
  end

  it "deletes rows when an invitation is removed" do
    create(:guest, household:)
    household.event_invitations.find_by(event: events.first).destroy!
    expect(Rsvp.where(event: events.first)).to be_empty
    expect(Rsvp.count).to eq(2)
  end

  it "removes a guest's rows with the guest" do
    guest = create(:guest, household:)
    expect { guest.destroy! }.to change(Rsvp, :count).from(3).to(0)
  end

  it "handles households with no guests or no invitations" do
    expect { described_class.call(household) }.not_to raise_error
    empty = create(:household)
    create(:guest, household: empty)
    expect { described_class.call(empty) }.not_to change(Rsvp, :count)
  end

  it "uses a constant number of queries regardless of guest count" do
    create_list(:guest, 5, household:)
    count = lambda do
      n = 0
      sub = ActiveSupport::Notifications.subscribe("sql.active_record") { |*, p| n += 1 unless p[:name] == "SCHEMA" }
      described_class.call(household)
      ActiveSupport::Notifications.unsubscribe(sub)
      n
    end
    small = count.call
    create_list(:guest, 10, household:)
    expect(count.call).to eq(small)
  end
end

require "rails_helper"

RSpec.describe Rsvps::Record do
  let(:household) { create(:household) }
  let(:event) { create(:event, wedding: household.wedding) }
  let!(:invitation) { create(:event_invitation, household:, event:) }
  let!(:guest) { create(:guest, household:) }
  let(:organizer) { create(:user, name: "Asha Organizer") }

  def record(status: "attending", source: :guest, actor: :guest_link, ev: event)
    described_class.call(guest:, event: ev, status:, source:, actor:)
  end

  it "moves pending to attending and logs one change" do
    rsvp = nil
    expect { rsvp = record }.to change(RsvpChange, :count).by(1)
    expect(rsvp).to have_attributes(status: "attending", source: "guest", last_changed_by: "guest link")
    expect(rsvp.responded_at).to be_present
    expect(RsvpChange.last).to have_attributes(
      kind: "rsvp", old_value: "pending", new_value: "attending", actor_label: "guest link",
      rsvp_id: rsvp.id, household_id: household.id, wedding_id: household.wedding_id
    )
  end

  it "writes nothing when the status is unchanged" do
    record
    rsvp = Rsvp.find_by!(guest:, event:)
    expect { record(source: :organizer, actor: organizer) }.not_to change(RsvpChange, :count)
    expect(rsvp.reload).to have_attributes(source: "guest", last_changed_by: "guest link")
  end

  it "raises NotInvited when the guest has no row for the event" do
    other = create(:event, wedding: household.wedding)
    expect { record(ev: other) }.to raise_error(Rsvps::NotInvited)
  end

  it "stores organizer source and the user's name" do
    rsvp = record(status: "declined", source: :organizer, actor: organizer)
    expect(rsvp).to have_attributes(source: "organizer", last_changed_by: "Asha Organizer")
    expect(RsvpChange.last.actor_label).to eq("Asha Organizer")
  end

  it "falls back to the email when the user has no name" do
    user = create(:user, name: nil)
    record(source: :organizer, actor: user)
    expect(RsvpChange.last.actor_label).to eq(user.email)
  end

  it "logs the guest's current household even when the passed guest is stale" do
    stale = Guest.find(guest.id)
    other = create(:household, wedding: household.wedding)
    Guest.find(guest.id).update_column(:household_id, other.id)
    described_class.call(guest: stale, event:, status: "attending", source: :guest, actor: :guest_link)
    expect(RsvpChange.last).to have_attributes(household_id: other.id, wedding_id: other.wedding_id)
  end

  it "rejects unknown actors, sources and statuses" do
    expect { record(actor: "someone") }.to raise_error(ArgumentError)
    expect { record(source: :bogus) }.to raise_error(ArgumentError)
    expect { record(status: "maybe") }.to raise_error(ArgumentError)
    expect(RsvpChange.count).to eq(0)
  end

  it "makes persisted changes read-only" do
    record
    change = RsvpChange.last
    expect { change.update!(new_value: "x") }.to raise_error(ActiveRecord::ReadOnlyRecord)
    expect { change.destroy }.to raise_error(ActiveRecord::ReadOnlyRecord)
  end

  it "keeps history, with rsvp_id nulled, when the guest is removed" do
    record
    expect { guest.destroy! }.not_to raise_error
    expect(RsvpChange.last.rsvp_id).to be_nil
  end

  it "deletes changes with the household and the wedding" do
    record
    wedding = household.wedding
    expect { wedding.destroy! }.to change(RsvpChange, :count).by(-1)
  end

  describe "Household#regenerate_token!" do
    it "replaces the token and logs a fingerprint only" do
      old = household.token
      expect { household.regenerate_token!(actor: organizer) }.to change(RsvpChange, :count).by(1)
      expect(household.reload.token).not_to eq(old)
      expect(Household.find_by(token: old)).to be_nil
      change = RsvpChange.last
      expect(change).to have_attributes(kind: "token_regenerated", rsvp_id: nil, actor_label: "Asha Organizer",
                                        old_value: old.first(6), new_value: household.token.first(6))
    end
  end
end

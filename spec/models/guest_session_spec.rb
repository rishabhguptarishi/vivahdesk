require "rails_helper"

RSpec.describe GuestSession, type: :model do
  it "ends when the number leaves the family, the family is discarded or 90 days pass" do
    raj = create(:guest, phone: "+919876543210")
    session = create_guest_session(household: raj.household)
    expect(session.usable?).to be(true)
    travel(91.days) { expect(session.reload.usable?).to be(false) }
    raj.update!(phone: "+919811111222")
    expect(GuestSession.exists?(session.id)).to be(false)
  end

  it "keeps the session while another member still has the number" do
    raj = create(:guest, phone: "+919876543210")
    create(:guest, household: raj.household, phone: "+919876543210")
    session = create_guest_session(household: raj.household)
    raj.update!(phone: "+919811111222")
    expect(GuestSession.exists?(session.id)).to be(true)
  end

  it "ends when the guest holding the number is destroyed" do
    raj = create(:guest, phone: "+919876543210")
    session = create_guest_session(household: raj.household)
    raj.destroy!
    expect(GuestSession.exists?(session.id)).to be(false)
  end

  it "is not usable once the family or wedding is discarded" do
    raj = create(:guest, phone: "+919876543210")
    session = create_guest_session(household: raj.household)
    raj.household.update_column(:discarded_at, Time.current)
    expect(session.reload.usable?).to be(false)
    raj.household.update_column(:discarded_at, nil)
    raj.household.wedding.update_column(:discarded_at, Time.current)
    expect(session.reload.usable?).to be(false)
  end

  it "is deleted with its push subscriptions when the family is discarded" do
    raj = create(:guest, phone: "+919876543210")
    session = create_guest_session(household: raj.household)
    raj.household.discard!
    expect(GuestSession.exists?(session.id)).to be(false)
  end

  describe "#seen!" do
    it "updates last_seen_at only when older than an hour" do
      session = create_guest_session(last_seen_at: 30.minutes.ago)
      expect { session.seen! }.not_to(change { session.reload.last_seen_at })
      session.update_column(:last_seen_at, 2.hours.ago)
      expect { session.seen! }.to(change { session.reload.last_seen_at })
    end
  end

  it "labels history rows with the masked number" do
    expect(RsvpChange.actor_label(create_guest_session)).to eq("family (+91 98•••••210)")
  end
end

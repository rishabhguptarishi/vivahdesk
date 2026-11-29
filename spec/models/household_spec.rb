require "rails_helper"

RSpec.describe Household do
  it "generates a unique URL-safe token of at least 128 bits on create" do
    a = create(:household)
    b = create(:household)
    expect(a.token.length).to be >= 22
    expect(a.token).to match(/\A[A-Za-z0-9_-]+\z/)
    expect(a.token).not_to eq(b.token)
  end

  it "ignores a token supplied through assignment of attributes" do
    household = create(:household, token: "x")
    expect(household.token).not_to eq("x")
  end

  it "allows the token to be replaced on a persisted household" do
    household = create(:household)
    fresh = SecureRandom.urlsafe_base64(16)
    expect { household.update!(token: fresh) }.not_to raise_error
    expect(household.reload.token).to eq(fresh)
  end

  it "defaults locale to the wedding's default locale" do
    wedding = create(:wedding, default_locale: "hi")
    expect(create(:household, wedding:).locale).to eq("hi")
  end

  it "requires a name, a valid side and at least one seat" do
    expect(build(:household, name: "")).not_to be_valid
    expect(build(:household, side: "x")).not_to be_valid
    expect(build(:household, seats_allowed: 0)).not_to be_valid
  end

  it "computes open seats, never below zero" do
    household = create(:household, seats_allowed: 5)
    create_list(:guest, 3, household:)
    expect(household.open_seats).to eq(2)
    household.update!(seats_allowed: 1)
    expect(household.open_seats).to eq(0)
  end

  it "lets a wedding with events, guests and rsvps be destroyed" do
    household = create(:household)
    event = create(:event, wedding: household.wedding)
    create(:event_invitation, household:, event:)
    create(:guest, household:)
    expect { household.wedding.destroy! }.not_to raise_error
    expect([ described_class, Guest, EventInvitation, Rsvp ].map(&:count)).to eq([ 0, 0, 0, 0 ])
  end

  it "has a kept scope" do
    kept = create(:household)
    create(:household, discarded_at: Time.current)
    expect(described_class.kept).to contain_exactly(kept)
  end

  it "destroys guests, invitations and rsvps with it" do
    household = create(:household)
    event = create(:event, wedding: household.wedding)
    create(:event_invitation, household:, event:)
    create(:guest, household:)
    expect { household.destroy! }.to change(Rsvp, :count).from(1).to(0)
                                 .and change(Guest, :count).by(-1)
  end
end

RSpec.describe EventInvitation do
  it "rejects an event from another wedding" do
    invitation = build(:event_invitation, event: create(:event))
    expect(invitation).not_to be_valid
  end

  it "is unique per household and event" do
    existing = create(:event_invitation)
    expect(build(:event_invitation, household: existing.household, event: existing.event)).not_to be_valid
  end
end

RSpec.describe Rsvp do
  it "defaults to pending" do
    household = create(:household)
    expect(create(:rsvp, guest: create(:guest, household:)).status).to eq("pending")
  end

  it "rejects an event from another wedding" do
    expect(build(:rsvp, event: create(:event))).not_to be_valid
  end

  it "rejects unknown statuses" do
    expect(build(:rsvp, status: "maybe")).not_to be_valid
  end
end

RSpec.describe Guest do
  it "requires a name and valid enums" do
    expect(build(:guest, name: "")).not_to be_valid
    expect(build(:guest, age_group: "x")).not_to be_valid
    expect(build(:guest, meal_preference: "x")).not_to be_valid
    expect(build(:guest, meal_preference: nil)).to be_valid
  end
end

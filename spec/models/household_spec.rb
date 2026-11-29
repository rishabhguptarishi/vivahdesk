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

  it "has a pending response, reminders on and no responded_at by default" do
    household = create(:household)
    expect(household).to be_response_pending
    expect(household.whatsapp_reminders).to be(true)
    expect(household.responded_at).to be_nil
  end

  it "has prefixed response predicates" do
    expect(build(:household, response: "attending")).to be_response_attending
    expect(build(:household, response: "declined")).to be_response_declined
    expect(build(:household, response: "maybe")).not_to be_valid
  end

  it "limits the dietary note to 500 characters" do
    expect(build(:household, dietary_note: "a" * 501)).not_to be_valid
    expect(build(:household, dietary_note: "a" * 500)).to be_valid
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

RSpec.describe Household, "phone and guest link" do
  let(:household) { create(:household, phone: "98765 43210") }

  it "normalizes the phone before validation" do
    expect(household.phone).to eq("+919876543210")
  end

  it "rejects a present but unparseable phone" do
    household = build(:household, phone: "12")
    expect(household).not_to be_valid
    expect(household.errors[:phone]).to include("is not a valid phone number")
  end

  it "allows a blank phone" do
    expect(build(:household, phone: " ")).to be_valid
    expect(create(:household, phone: " ").phone).to be_nil
  end

  describe "#guest_url" do
    around do |example|
      x = Rails.configuration.x
      host, protocol = x.app_host, x.app_protocol
      example.run
    ensure
      x.app_host, x.app_protocol = host, protocol
    end

    it "uses the configured host, protocol and the current token" do
      Rails.configuration.x.app_host = "rsvp.example.org"
      Rails.configuration.x.app_protocol = "https"
      expect(household.guest_url).to eq("https://rsvp.example.org/i/#{household.token}")
    end

    it "follows a regenerated token" do
      old = household.token
      household.regenerate_token!(actor: create(:user))
      expect(household.guest_url).to end_with("/i/#{household.token}")
      expect(household.guest_url).not_to include(old)
    end

    it "raises a clear error when the host is not configured" do
      Rails.configuration.x.app_host = nil
      expect { household.guest_url }.to raise_error(/APP_HOST/)
    end
  end
end

RSpec.describe Guest, "phone" do
  it "normalizes and validates the phone" do
    expect(create(:guest, phone: "98765 43210").phone).to eq("+919876543210")
    guest = build(:guest, phone: "12")
    expect(guest).not_to be_valid
    expect(guest.errors[:phone]).to include("is not a valid phone number")
  end
end

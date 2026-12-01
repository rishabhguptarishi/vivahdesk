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

  it "requires a name and a valid side" do
    expect(build(:household, name: "")).not_to be_valid
    expect(build(:household, side: "x")).not_to be_valid
  end

  it "lets a wedding with events, guests and travel plans be destroyed" do
    household = create(:household)
    create(:event, wedding: household.wedding)
    create(:travel_plan, household:, guest: create(:guest, household:))
    expect { household.wedding.destroy! }.not_to raise_error
    expect([ described_class, Guest, TravelPlan ].map(&:count)).to eq([ 0, 0, 0 ])
  end

  it "has a kept scope" do
    kept = create(:household)
    create(:household, discarded_at: Time.current)
    expect(described_class.kept).to contain_exactly(kept)
  end

  it "destroys guests and travel plans with it" do
    household = create(:household)
    create(:travel_plan, household:, guest: create(:guest, household:))
    expect { household.destroy! }.to change(TravelPlan, :count).by(-1).and change(Guest, :count).by(-1)
  end
end

RSpec.describe Guest do
  it "requires a name and valid enums" do
    expect(build(:guest, name: "")).not_to be_valid
    expect(build(:guest, age_group: "x")).not_to be_valid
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

RSpec.describe Household, "#regenerate_token!" do
  it "logs only a short fingerprint of each token and retires the old one" do
    household = create(:household)
    old = household.token
    household.regenerate_token!(actor: create(:user, name: "Asha Rao"))

    change = household.rsvp_changes.last
    expect(change).to have_attributes(kind: "token_regenerated", actor_label: "Asha Rao",
                                      old_value: old.first(6), new_value: household.token.first(6))
    expect(change.old_value.length).to eq(6)
    expect(described_class.find_by(token: old)).to be_nil
    expect(described_class.find_by(token: household.token)).to eq(household)
  end

  it "revokes the household's push subscriptions but keeps other households'" do
    household = create(:household)
    other = create(:push_subscription, household: create(:household))
    create_list(:push_subscription, 2, household:)

    expect { household.regenerate_token!(actor: create(:user)) }.to change { household.push_subscriptions.count }.from(2).to(0)
    expect(PushSubscription.exists?(other.id)).to be(true)
  end

  it "keeps the subscriptions when the transaction rolls back" do
    household = create(:household)
    create(:push_subscription, household:)
    allow(household.rsvp_changes).to receive(:create!).and_raise(ActiveRecord::RecordInvalid)

    expect { household.regenerate_token!(actor: create(:user)) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(household.reload.push_subscriptions.count).to eq(1)
  end

  it "lists member phones as login numbers and finds households by phone" do
    household = create(:household)
    create(:guest, household:, phone: "+919876543210")
    create(:guest, household:, phone: nil)
    expect(household.login_numbers).to eq([ "+919876543210" ])
    expect(household.wedding.households_for_phone("+919876543210")).to eq([ household ])
    household.discard!
    expect(household.wedding.households_for_phone("+919876543210")).to be_empty
  end
end

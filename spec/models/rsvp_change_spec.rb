require "rails_helper"

RSpec.describe RsvpChange do
  %w[response member_added member_removed travel_changed login_number_added login_number_removed request_approved request_declined].each do |kind|
    it "accepts the #{kind} kind" do
      household = create(:household)
      change = described_class.new(wedding: household.wedding, household:, kind:, actor_label: "Guest")
      expect(change).to be_valid
    end
  end

  describe "append-only rows" do
    let(:household) { create(:household) }
    let(:row) { described_class.create!(wedding: household.wedding, household:, kind: "response", actor_label: "Asha") }

    it "refuses updates and destroys of a persisted row" do
      expect { row.update!(actor_label: "Other") }.to raise_error(ActiveRecord::ReadOnlyRecord)
      expect { row.destroy! }.to raise_error(ActiveRecord::ReadOnlyRecord)
      expect(described_class.find(row.id).actor_label).to eq("Asha")
    end

    it "is removed with its household and with its wedding" do
      row
      expect { household.destroy! }.to change(described_class, :count).by(-1)
      other = create(:household)
      described_class.create!(wedding: other.wedding, household: other, kind: "response", actor_label: "x")
      expect { other.wedding.destroy! }.to change(described_class, :count).by(-1)
    end
  end

  describe ".actor_label" do
    it "uses a user's name, falling back to the email" do
      expect(described_class.actor_label(build(:user, name: "Asha Rao"))).to eq("Asha Rao")
      user = build(:user, name: "")
      expect(described_class.actor_label(user)).to eq(user.email)
    end

    it "labels the guest link and rejects anything else" do
      expect(described_class.actor_label(:guest_link)).to eq("guest link")
      expect { described_class.actor_label("someone") }.to raise_error(ArgumentError)
    end
  end
end

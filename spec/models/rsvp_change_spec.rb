require "rails_helper"

RSpec.describe RsvpChange do
  %w[response member_added member_removed travel_changed].each do |kind|
    it "accepts the #{kind} kind" do
      household = create(:household)
      change = described_class.new(wedding: household.wedding, household:, kind:, actor_label: "Guest")
      expect(change).to be_valid
    end
  end
end

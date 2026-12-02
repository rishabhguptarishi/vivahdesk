require "rails_helper"

RSpec.describe Membership, type: :model do
  it "accepts every role and rejects others" do
    expect(described_class::ROLES).to eq(%w[owner organizer bride groom])
    %w[owner organizer bride groom].each { |role| expect(build(:membership, role: role)).to be_valid }
    expect(build(:membership, role: "aunt")).not_to be_valid
  end
end

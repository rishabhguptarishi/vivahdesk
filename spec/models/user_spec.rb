require "rails_helper"

RSpec.describe User, type: :model do
  it "normalizes the email by stripping and downcasing" do
    user = User.create!(email: "  Asha@Example.COM ")
    expect(user.email).to eq("asha@example.com")
  end

  it "requires a unique email" do
    create(:user, email: "a@example.com")
    expect(build(:user, email: "A@example.com")).not_to be_valid
  end

  it "allows a blank name" do
    expect(User.new(email: "a@example.com", name: nil)).to be_valid
  end

  it "rejects an unavailable locale" do
    expect(build(:user, locale: "fr")).not_to be_valid
    expect(build(:user, locale: "hi")).to be_valid
  end
end

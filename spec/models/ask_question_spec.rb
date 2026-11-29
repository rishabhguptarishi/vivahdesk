require "rails_helper"

RSpec.describe AskQuestion do
  let(:wedding) { create(:wedding) }
  let(:user) { create(:user) }
  let(:household) { create(:household, wedding:) }

  it "is valid with a user as the asker, or a household, with defaults" do
    organizer = described_class.create!(wedding:, user:, question: "Who is coming?")
    guest = described_class.create!(wedding:, household:, question: "When is the haldi?")
    expect(organizer).to have_attributes(status: "pending", tools_used: [], input_tokens: 0, output_tokens: 0, asker_type: "organizer")
    expect(guest.asker_type).to eq("guest")
  end

  it "needs exactly one asker" do
    both = described_class.new(wedding:, user:, household:, question: "q")
    neither = described_class.new(wedding:, question: "q")
    expect([ both, neither ].map(&:valid?)).to eq([ false, false ])
    expect(both.errors[:base]).to eq([ "must be asked by one organizer or one household" ])
  end

  it "limits the question to 500 characters and requires it" do
    expect(described_class.new(wedding:, user:, question: "a" * 501)).not_to be_valid
    expect(described_class.new(wedding:, user:, question: "a" * 500)).to be_valid
    expect(described_class.new(wedding:, user:, question: " ")).not_to be_valid
  end

  it "rejects an unknown status" do
    expect(described_class.new(wedding:, user:, question: "q", status: "nope")).not_to be_valid
  end

  it "keeps the log when its user is deleted" do
    question = described_class.create!(wedding:, user:, question: "q")
    user.destroy!
    expect(question.reload.user_id).to be_nil
  end
end

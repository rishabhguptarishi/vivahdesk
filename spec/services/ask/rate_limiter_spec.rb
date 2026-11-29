require "rails_helper"

RSpec.describe Ask::RateLimiter do
  include ActiveSupport::Testing::TimeHelpers

  around do |example|
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    example.run
  ensure
    Rails.cache = original
  end

  it "allows 20 questions an hour per asker and refuses the 21st" do
    results = Array.new(21) { described_class.allow?("ask:user:1") }
    expect(results.first(20)).to all(be true)
    expect(results.last).to be false
  end

  it "counts each asker separately" do
    20.times { described_class.allow?("ask:user:1") }
    expect(described_class.allow?("ask:user:2")).to be true
    expect(described_class.allow?("ask:household:1")).to be true
  end

  it "starts a fresh count after an hour" do
    21.times { described_class.allow?("ask:user:1") }
    travel(61.minutes) { expect(described_class.allow?("ask:user:1")).to be true }
  end

  it "is false when the count cannot be stored" do
    allow(Rails.cache).to receive(:increment).and_return(nil)
    expect(described_class.allow?("ask:user:1")).to be false
  end
end

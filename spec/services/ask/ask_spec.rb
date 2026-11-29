require "rails_helper"

RSpec.describe Ask do
  around do |example|
    original = Rails.configuration.x.anthropic_client
    example.run
  ensure
    Rails.configuration.x.anthropic_client = original
  end

  it "is disabled without a client (no ANTHROPIC_API_KEY) and enabled with one" do
    Rails.configuration.x.anthropic_client = nil
    expect(described_class.enabled?).to be false
    expect(described_class.client).to be_nil
    Rails.configuration.x.anthropic_client = Object.new
    expect(described_class.enabled?).to be true
  end

  it "builds a client in the initializer only when ANTHROPIC_API_KEY is present" do
    initializer = Rails.root.join("config/initializers/anthropic.rb")
    stub_const("ENV", ENV.to_h.merge("ANTHROPIC_API_KEY" => ""))
    Rails.configuration.x.anthropic_client = nil
    load initializer
    expect(described_class.enabled?).to be false

    stub_const("ENV", ENV.to_h.merge("ANTHROPIC_API_KEY" => "sk-test"))
    load initializer
    expect(described_class.client).to be_a(Anthropic::Client)
    expect(described_class.enabled?).to be true
  end
end

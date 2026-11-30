require "rails_helper"

RSpec.describe "config/database.yml" do
  let(:config) { Rails.application.config.database_configuration }

  it "has a flat production section on the single primary database" do
    production = config.fetch("production")
    expect(production).to include("adapter" => "postgresql", "pool" => be_present)
    expect(production).to have_key("url")
    expect(production.values).to all(satisfy { |v| !v.is_a?(Hash) })
  end

  it "has no nested primary under test and no separate queue/cache/cable databases" do
    expect(config.fetch("test")).not_to have_key("primary")
    expect(config.fetch("test")).to include("database" => "wedding_manager_test")
    expect(config.values.flat_map(&:keys)).not_to include("cache", "queue", "cable")
  end
end

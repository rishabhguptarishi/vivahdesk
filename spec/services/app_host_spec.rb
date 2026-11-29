require "rails_helper"

RSpec.describe AppHost do
  it "raises in production when the host is blank" do
    expect { described_class.verify!(host: nil, env: "production") }.to raise_error(AppHost::Missing, /APP_HOST/)
    expect { described_class.verify!(host: "", env: "production") }.to raise_error(AppHost::Missing)
  end

  it "passes in production when the host is present" do
    expect { described_class.verify!(host: "rsvp.example.com", env: "production") }.not_to raise_error
  end

  it "never raises outside production" do
    %w[development test].each do |env|
      expect { described_class.verify!(host: nil, env: env) }.not_to raise_error
    end
  end
end

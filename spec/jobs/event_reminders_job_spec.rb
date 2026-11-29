require "rails_helper"

RSpec.describe EventRemindersJob do
  it "runs the dispatch" do
    expect(Reminders::Dispatch).to receive(:call).and_return(0)
    described_class.perform_now
  end

  it "is scheduled every five minutes in production" do
    config = YAML.safe_load(ERB.new(Rails.root.join("config/recurring.yml").read).result, aliases: true)
    expect(config.fetch("production").values).to include(
      a_hash_including("class" => "EventRemindersJob", "schedule" => "every 5 minutes")
    )
  end
end

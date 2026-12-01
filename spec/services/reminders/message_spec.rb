require "rails_helper"

RSpec.describe Reminders::Message do
  let(:wedding) { create(:wedding, time_zone: "Asia/Kolkata") }
  let(:household) { create(:household, wedding:) }
  let(:event) { create(:event, wedding:, name: "Sangeet", venue_name: "Grand Hall", starts_at: Time.utc(2027, 2, 10, 12, 30)) }

  it "links to the wedding invite" do
    expect(described_class.new(event, household).template_params.last).to eq(wedding.invite_url)
  end
end

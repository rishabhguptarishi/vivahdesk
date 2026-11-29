require "rails_helper"

RSpec.describe EventReminder do
  let(:event) { create(:event) }
  let(:household) { create(:household, wedding: event.wedding) }

  it "allows one row per event, household and channel" do
    described_class.create!(event:, household:, channel: "push", sent_at: Time.current)
    described_class.create!(event:, household:, channel: "whatsapp", sent_at: Time.current)
    expect { described_class.create!(event:, household:, channel: "push", sent_at: Time.current) }
      .to raise_error(ActiveRecord::RecordInvalid)
    expect(build(:event_reminder, event:, household:, channel: "sms")).not_to be_valid
  end
end

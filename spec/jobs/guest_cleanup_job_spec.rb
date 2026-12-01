require "rails_helper"

RSpec.describe GuestCleanupJob, type: :job do
  def code(wedding, expires_at) = PhoneLoginCode.create!(wedding:, phone: "+919876543210", expires_at:)

  it "removes expired sessions, old codes and old declined requests only" do
    old_session = create_guest_session(last_seen_at: 91.days.ago)
    live_session = create_guest_session(last_seen_at: 1.day.ago)
    PushSubscription.create!(guest_session: old_session, household: old_session.household, endpoint: "https://fcm.googleapis.com/a", p256dh: "k", auth: "a")
    wedding = create(:wedding)
    old_code = code(wedding, 2.days.ago)
    fresh_code = code(wedding, 5.minutes.from_now)
    old_declined = create(:guest_request, status: "declined", decided_at: 31.days.ago)
    recent_declined = create(:guest_request, status: "declined", decided_at: 5.days.ago)
    old_approved = create(:guest_request, status: "approved", decided_at: 60.days.ago)
    pending = create(:guest_request)

    described_class.perform_now

    expect(GuestSession.where(id: [ old_session.id, live_session.id ]).pluck(:id)).to eq([ live_session.id ])
    expect(PushSubscription.count).to eq(0)
    expect(PhoneLoginCode.where(id: [ old_code.id, fresh_code.id ]).pluck(:id)).to eq([ fresh_code.id ])
    expect(GuestRequest.pluck(:id)).to contain_exactly(recent_declined.id, old_approved.id, pending.id)
    expect(GuestRequest.exists?(old_declined.id)).to be(false)
  end

  it "is registered to run daily in production" do
    task = YAML.safe_load(ERB.new(Rails.root.join("config/recurring.yml").read).result, aliases: true).dig("production", "guest_cleanup")
    expect(task).to include("class" => "GuestCleanupJob", "queue" => "default", "schedule" => "every day at 4am")
  end
end

module GuestHelpers
  # Logs a guest in through the real flow: send a code, read it from the log
  # sender, verify it.
  def guest_log_in(wedding, phone)
    post guest_login_path(invite_token: wedding.invite_token), params: { phone: }
    code = Otp::LogSender.deliveries.last[:code]
    post verify_guest_login_path(invite_token: wedding.invite_token), params: { code: }
  end

  # Sends a code to a number on no family and verifies it, leaving the
  # verified-number cookie set.
  def verify_unknown(wedding, phone)
    guest_log_in(wedding, phone)
  end

  def create_guest_session(household: nil, phone: "+919876543210", last_seen_at: Time.current)
    household ||= create(:household).tap { |h| create(:guest, household: h, phone:) }
    GuestSession.create!(wedding: household.wedding, household:, phone:, last_seen_at:)
  end
end

RSpec.configure do |config|
  config.include GuestHelpers, type: :request
  config.include GuestHelpers, type: :model
  config.include GuestHelpers, type: :job
end

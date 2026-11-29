# A short-lived, single-use, 6-digit emailed code. Only a salted digest of the
# code is stored; the plain code exists only in the email.
class LoginCode < ApplicationRecord
  LIFETIME = 10.minutes
  MAX_ATTEMPTS = 5

  normalizes :email, with: ->(email) { email.strip.downcase }

  scope :active, -> { where(used_at: nil).where("expires_at > ?", Time.current) }

  class << self
    # Issues a fresh code (invalidating earlier ones) and returns the plain code.
    def issue_for(email)
      code = format("%06d", SecureRandom.random_number(1_000_000))
      salt = SecureRandom.hex(16)
      transaction do
        where(email: normalize_value_for(:email, email), used_at: nil).update_all(used_at: Time.current)
        create!(email: email, salt: salt, code_digest: digest(code, salt), expires_at: LIFETIME.from_now)
      end
      code
    end

    # Returns the User (created on first success) or nil.
    def verify(email:, code:)
      email = normalize_value_for(:email, email.to_s)
      transaction do
        record = active.where(email: email).order(:id).lock.last
        next unless record && record.attempts < MAX_ATTEMPTS

        record.increment!(:attempts)
        next unless record.matches?(code)

        record.update!(used_at: Time.current)
        User.find_or_create_by!(email: email)
      end
    end

    def digest(code, salt)
      OpenSSL::Digest::SHA256.hexdigest("#{salt}:#{code}")
    end
  end

  def matches?(code)
    ActiveSupport::SecurityUtils.secure_compare(self.class.digest(code.to_s.strip, salt), code_digest)
  end
end

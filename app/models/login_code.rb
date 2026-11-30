# A short-lived, single-use, 6-digit emailed code. Only a salted digest of the
# code is stored; the plain code exists only in the email.
class LoginCode < ApplicationRecord
  LIFETIME = 10.minutes
  MAX_ATTEMPTS = 5
  # At most this many codes are issued per email in ISSUE_WINDOW, and
  # verification accepts any of the email's newest VALID_CODES live codes, so
  # repeated requests (from anyone) cannot lock the owner out.
  ISSUE_LIMIT = 3
  ISSUE_WINDOW = 10.minutes
  VALID_CODES = 3

  normalizes :email, with: ->(email) { email.strip.downcase }

  scope :active, -> { where(used_at: nil).where("expires_at > ?", Time.current) }

  class << self
    # Issues a fresh code and returns the plain code, or nil when the email has
    # already had ISSUE_LIMIT codes in the window (nothing is created then).
    # Earlier codes stay valid (see .verify).
    def issue_for(email)
      return if issue_limit_reached?(email)

      code = format("%06d", SecureRandom.random_number(1_000_000))
      salt = SecureRandom.hex(16)
      create!(email: email, salt: salt, code_digest: digest(code, salt), expires_at: LIFETIME.from_now)
      code
    end

    # Returns the User (created on first success) or nil.
    def verify(email:, code:)
      email = normalize_value_for(:email, email.to_s)
      transaction do
        candidates = active.where(email: email).order(id: :desc).limit(VALID_CODES).lock.to_a
                           .select { |record| record.attempts < MAX_ATTEMPTS }
        # Attempts are counted per code; every candidate is checked so timing
        # does not reveal which one matched.
        matched = candidates.map { |record| record.increment!(:attempts) && record.matches?(code) }.any?
        next unless matched

        active.where(email: email).update_all(used_at: Time.current)
        User.find_or_create_by!(email: email)
      end
    end

    # Atomic per-email counter in Rails.cache keyed on a digest of the normalized
    # email (never the raw address). The window starts at the first issue.
    def issue_limit_reached?(email)
      key = "login_code_issue:#{OpenSSL::Digest::SHA256.hexdigest(normalize_value_for(:email, email.to_s))}"
      count = Rails.cache.increment(key, 1, expires_in: ISSUE_WINDOW)
      count.to_i > ISSUE_LIMIT
    end

    def digest(code, salt)
      OpenSSL::Digest::SHA256.hexdigest("#{salt}:#{code}")
    end
  end

  def matches?(code)
    ActiveSupport::SecurityUtils.secure_compare(self.class.digest(code.to_s.strip, salt), code_digest)
  end
end

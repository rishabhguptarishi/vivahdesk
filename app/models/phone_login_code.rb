# A short-lived, single-use, 6-digit code sent to a guest's phone, scoped to one
# wedding. Only a salted digest of the code is stored. Mirrors LoginCode on
# purpose (duplicated, not shared). A blank or invalid number never touches the
# database: issue_for returns nil and verify returns false.
class PhoneLoginCode < ApplicationRecord
  LIFETIME = 10.minutes
  MAX_ATTEMPTS = 5
  # At most ISSUE_LIMIT codes per wedding+number in ISSUE_WINDOW; verification
  # accepts any of the newest VALID_CODES live codes.
  ISSUE_LIMIT = 3
  ISSUE_WINDOW = 10.minutes
  VALID_CODES = 3

  belongs_to :wedding

  scope :active, -> { where(used_at: nil).where("expires_at > ?", Time.current) }

  class << self
    # Returns the plain 6-digit code, or nil for an invalid number or when the
    # number is over the issue limit (nothing is created then).
    def issue_for(wedding:, phone:)
      phone = PhoneNumber.normalize(phone)
      return if phone.nil? || issue_limit_reached?(wedding, phone)

      code = format("%06d", SecureRandom.random_number(1_000_000))
      salt = SecureRandom.hex(16)
      create!(wedding: wedding, phone: phone, salt: salt, code_digest: digest(code, salt),
              expires_at: LIFETIME.from_now)
      code
    end

    # True when the code matches one of the number's newest live codes; then all
    # of that wedding+number's live codes are used up.
    def verify(wedding:, phone:, code:)
      phone = PhoneNumber.normalize(phone)
      return false if phone.nil?

      transaction do
        scope = active.where(wedding_id: wedding.id, phone: phone)
        candidates = scope.order(id: :desc).limit(VALID_CODES).lock.to_a
                          .select { |record| record.attempts < MAX_ATTEMPTS }
        # Attempts are counted per code; every candidate is checked so timing
        # does not reveal which one matched.
        matched = candidates.map { |record| record.increment!(:attempts) && record.matches?(code) }.any?
        next false unless matched

        scope.update_all(used_at: Time.current)
        true
      end
    end

    def issue_limit_reached?(wedding, phone)
      key = "phone_code_issue:#{wedding.id}:#{OpenSSL::Digest::SHA256.hexdigest(phone)}"
      Rails.cache.increment(key, 1, expires_in: ISSUE_WINDOW).to_i > ISSUE_LIMIT
    end

    def digest(code, salt)
      OpenSSL::Digest::SHA256.hexdigest("#{salt}:#{code}")
    end
  end

  def matches?(code)
    ActiveSupport::SecurityUtils.secure_compare(self.class.digest(code.to_s.strip, salt), code_digest)
  end
end

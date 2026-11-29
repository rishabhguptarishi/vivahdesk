# Stores `phone` in E.164. A blank phone becomes nil; a present phone that cannot
# be parsed is kept as typed and fails validation.
module NormalizesPhone
  extend ActiveSupport::Concern

  included do
    before_validation :normalize_phone
    validate :phone_parseable
  end

  private

  def normalize_phone
    raw = phone.to_s.strip
    self.phone = raw.empty? ? nil : (PhoneNumber.normalize(raw) || raw)
  end

  def phone_parseable
    errors.add(:phone, :invalid_phone) if phone.present? && PhoneNumber.normalize(phone) != phone
  end
end

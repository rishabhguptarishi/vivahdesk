# Phone numbers are stored in E.164 (+<country><number>); India is assumed when
# no country code is given.
class PhoneNumber
  DEFAULT_COUNTRY = "IN".freeze

  # Returns the E.164 string, or nil when the input is blank or not a valid number.
  def self.normalize(raw)
    text = raw.to_s.strip
    return if text.empty?

    parsed = Phonelib.parse(text, DEFAULT_COUNTRY)
    parsed.e164 if parsed.valid?
  end
end

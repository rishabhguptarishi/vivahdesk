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

  # "+919876543321" -> "+91 98•••••321": country code, first two national digits,
  # bullets, last three digits. Blank input gives "".
  def self.mask(e164)
    return "" if e164.blank?

    parsed = Phonelib.parse(e164)
    national = parsed.raw_national.to_s
    return "" if national.length < 6

    "+#{parsed.country_code} #{national.first(2)}#{'•' * (national.length - 5)}#{national.last(3)}"
  end
end

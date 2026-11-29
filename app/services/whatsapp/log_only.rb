module Whatsapp
  # Default driver until a provider is chosen: sends nothing and logs a redacted
  # line (last 4 digits of the phone only; never the message values).
  class LogOnly < Provider
    def send_template(to:, template:, params:, locale:)
      Rails.logger.info("[whatsapp] to=******#{to.to_s.last(4)} template=#{template} locale=#{locale}")
      true
    end
  end
end

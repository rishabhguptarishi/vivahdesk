module Otp
  # Development and test driver: sends nothing, records deliveries in memory and
  # logs a redacted line. The code reaches the log in development only.
  class LogSender < Sender
    @deliveries = []

    class << self
      attr_reader :deliveries

      def clear
        @deliveries.clear
      end
    end

    def channels
      %i[whatsapp sms]
    end

    def deliver(phone:, code:, channel:, wedding_title:, locale:)
      self.class.deliveries << { phone:, code:, channel:, locale: }
      line = "[otp] #{channel} to ******#{phone.to_s.last(4)}"
      line += " code=#{code}" if Rails.env.development?
      Rails.logger.info(line)
      true
    end
  end
end

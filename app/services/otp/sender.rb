module Otp
  # Interface for a login code sender.
  class Sender
    # channel: :whatsapp or :sms. Returns true, raises Otp::DeliveryError on failure.
    def deliver(phone:, code:, channel:, wedding_title:, locale:)
      raise NotImplementedError, "#{self.class} must implement #deliver"
    end

    # Configured channels in preference order.
    def channels
      raise NotImplementedError, "#{self.class} must implement #channels"
    end
  end
end

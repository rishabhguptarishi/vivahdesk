# Sends login codes to guests. The sender is chosen with config.x.otp_sender.
module Otp
  class DeliveryError < StandardError; end

  def self.sender
    Rails.configuration.x.otp_sender.constantize.new
  end
end

module Push
  # Sends one notification to one subscription. Never raises, so one bad device
  # cannot stop a batch. :sent, :gone (the push service says the subscription no
  # longer exists, so the row is deleted) or :failed (row kept for a later try).
  class Sender
    def self.deliver(subscription, title:, body:, url:)
      return :failed unless Push.enabled? && PushSubscription.allowed_endpoint?(subscription.endpoint)

      WebPush.payload_send(
        message: { title:, body:, data: { url: } }.to_json,
        endpoint: subscription.endpoint, p256dh: subscription.p256dh, auth: subscription.auth,
        vapid: Push.vapid.slice(:subject, :public_key, :private_key),
        open_timeout: 5, read_timeout: 5
      )
      :sent
    rescue WebPush::ExpiredSubscription, WebPush::InvalidSubscription
      subscription.destroy
      :gone
    rescue StandardError => e
      # Only the class and the push host; the response body and keys stay out of logs.
      Rails.logger.warn("Push delivery failed: #{e.class} (#{subscription.endpoint_host})")
      :failed
    end
  end
end

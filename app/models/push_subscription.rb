# One browser or device that allowed reminder notifications. The keys are
# secrets of the push channel: never exported, logged or shown.
class PushSubscription < ApplicationRecord
  belongs_to :household

  validates :endpoint, presence: true, length: { maximum: 2000 }, uniqueness: true
  validates :p256dh, presence: true, length: { maximum: 200 }
  validates :auth, presence: true, length: { maximum: 50 }
  validate :endpoint_is_https

  def endpoint_host
    URI.parse(endpoint).host
  rescue URI::InvalidURIError
    nil
  end

  private

  def endpoint_is_https
    uri = URI.parse(endpoint.to_s)
    errors.add(:endpoint, :invalid) unless uri.is_a?(URI::HTTPS) && uri.host.present?
  rescue URI::InvalidURIError
    errors.add(:endpoint, :invalid)
  end
end

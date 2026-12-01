# One browser or device that allowed reminder notifications. The keys are
# secrets of the push channel: never exported, logged or shown.
class PushSubscription < ApplicationRecord
  # Only the browser vendors' push services; the server posts to this address,
  # so anything else (internal hosts, other ports, IP literals) is refused.
  ALLOWED_HOSTS = %w[fcm.googleapis.com updates.push.services.mozilla.com].freeze
  ALLOWED_HOST_SUFFIXES = %w[.push.apple.com .notify.windows.com].freeze
  MAX_PER_HOUSEHOLD = 10

  belongs_to :household
  belongs_to :guest_session, optional: true

  validates :endpoint, presence: true, length: { maximum: 2000 }, uniqueness: true
  validates :p256dh, presence: true, length: { maximum: 200 }
  validates :auth, presence: true, length: { maximum: 50 }
  validate :endpoint_is_allowed

  after_save :trim_household_subscriptions, if: :saved_change_to_household_id?

  def self.allowed_endpoint?(endpoint)
    uri = URI.parse(endpoint.to_s)
    host = uri.host.to_s.downcase
    return false unless uri.is_a?(URI::HTTPS) && uri.port == 443 && uri.userinfo.nil? && host.match?(/\A[a-z0-9.-]+\z/)

    ALLOWED_HOSTS.include?(host) || ALLOWED_HOST_SUFFIXES.any? { |suffix| host.end_with?(suffix) && host.length > suffix.length }
  rescue URI::InvalidURIError
    false
  end

  def endpoint_host
    URI.parse(endpoint).host
  rescue URI::InvalidURIError
    nil
  end

  private

  def endpoint_is_allowed
    errors.add(:endpoint, :not_allowed) unless self.class.allowed_endpoint?(endpoint)
  end

  # A household keeps its newest devices only (a device that just moved here counts as newest).
  def trim_household_subscriptions
    stale = household.push_subscriptions.order(updated_at: :desc, id: :desc).offset(MAX_PER_HOUSEHOLD).pluck(:id)
    PushSubscription.where(id: stale).delete_all if stale.any?
  end
end

# Web Push configuration. VAPID keys are read once at boot (config/initializers/web_push.rb).
module Push
  def self.vapid = Rails.configuration.x.vapid || {}

  def self.public_key = vapid[:public_key]

  def self.enabled? = %i[public_key private_key subject].all? { |key| vapid[key].present? }
end

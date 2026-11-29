# Ask: plain-language questions answered by Claude from read-only, role-scoped
# tools. See Ask::Engine.
module Ask
  def self.client = Rails.configuration.x.anthropic_client.presence

  def self.enabled? = client.present?
end

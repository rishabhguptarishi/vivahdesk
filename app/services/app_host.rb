# Guard for the host that guest links are built on.
module AppHost
  class Missing < StandardError; end

  # Raises in production when no host is configured; a no-op elsewhere.
  def self.verify!(host:, env: Rails.env)
    return unless env.to_s == "production"
    return if host.present?

    raise Missing, "APP_HOST is required in production (the host guest links point to, e.g. rsvp.example.com)"
  end
end

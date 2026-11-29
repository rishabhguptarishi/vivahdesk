require "ipaddr"

# Extra reverse-proxy addresses, from the comma-separated TRUSTED_PROXIES
# variable (IPs or CIDR ranges, e.g. "203.0.113.0/24,2001:db8::/32").
# Private ranges and loopback are always trusted by Rails and Rack; list a
# host's public proxy addresses here so the client IP (and with it the guest
# link rate limit) is the real visitor's, not the proxy's.
module TrustedProxies
  def self.parse(value)
    value.to_s.split(",").map(&:strip).compact_blank.map { |entry| IPAddr.new(entry) }
  end

  # A Rack::Request.ip_filter that also trusts the given networks.
  def self.ip_filter(extra, base)
    lambda do |ip|
      next true if base.call(ip)

      address = IPAddr.new(ip.to_s)
      extra.any? { |network| network.include?(address) }
    rescue IPAddr::Error
      false
    end
  end
end

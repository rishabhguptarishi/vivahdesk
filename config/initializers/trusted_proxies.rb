# Rack::Attack keys the guest-link throttle on Rack's req.ip, which has its own
# proxy list (Rack::Request.ip_filter); ActionDispatch's remote_ip uses
# config.action_dispatch.trusted_proxies. Teach both the same extra proxies.
require Rails.root.join("lib/trusted_proxies")

extra = TrustedProxies.parse(ENV["TRUSTED_PROXIES"])
if extra.any?
  Rails.application.config.action_dispatch.trusted_proxies = ActionDispatch::RemoteIp::TRUSTED_PROXIES + extra
  Rack::Request.ip_filter = TrustedProxies.ip_filter(extra, Rack::Request.ip_filter)
end

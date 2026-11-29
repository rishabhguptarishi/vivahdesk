# Throttles the public guest links (/i/:token). Counters live in Rails.cache
# (Solid Cache in production), so there is no extra infrastructure.
class Rack::Attack
  # Tokens are URL-safe base64; anything after them (format, slash) is ignored.
  GUEST_PATH = %r{\A/+i/+([A-Za-z0-9_-]+)}
  GUEST_PREFIX = %r{\A/+i/+}

  # The router decodes path segments (/i/%41BC is token ABC), so match on the
  # decoded path; undecodable input falls back to the raw path.
  decoded_path = lambda do |req|
    path = Rack::Utils.unescape_path(req.path)
    path.valid_encoding? ? path : req.path
  rescue ArgumentError
    req.path
  end

  self.cache.store = Rails.cache

  # Rack's own client IP: the last non-proxy hop, so a forged X-Forwarded-For
  # or Client-Ip cannot pick the counter. Unlike ActionDispatch's remote_ip it
  # never raises on conflicting spoof headers.
  client_ip = ->(req) { req.ip.to_s }

  throttle("guest/ip", limit: 60, period: 1.minute) do |req|
    client_ip.call(req) if decoded_path.call(req).match?(GUEST_PREFIX)
  end

  throttle("guest/token", limit: 30, period: 1.minute) do |req|
    decoded_path.call(req)[GUEST_PATH, 1]
  end

  # Static text only: nothing about any wedding or household.
  self.throttled_responder = lambda do |request|
    retry_after = (request.env["rack.attack.match_data"] || {})[:period].to_i
    body = <<~HTML
      <!DOCTYPE html>
      <html lang="#{I18n.default_locale}"><head><meta charset="utf-8"><title>#{I18n.t("guest.rate_limited.title")}</title>
      <meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex,nofollow"></head>
      <body style="font-family: sans-serif; max-width: 36rem; margin: 2rem auto; padding: 0 1rem">
      <h1>#{I18n.t("guest.rate_limited.title")}</h1><p>#{I18n.t("guest.rate_limited.body")}</p></body></html>
    HTML
    [ 429,
      { "Content-Type" => "text/html; charset=utf-8", "Retry-After" => retry_after.to_s,
        "X-Robots-Tag" => "noindex, nofollow", "Referrer-Policy" => "no-referrer" },
      [ body ] ]
  end
end

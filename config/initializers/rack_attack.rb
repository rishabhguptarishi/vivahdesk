# Throttles the public guest links (/w/:invite_token, and /i/:token until it goes). Counters live in Rails.cache
# (Solid Cache in production), so there is no extra infrastructure.
class Rack::Attack
  # Tokens are URL-safe base64; anything after them (format, slash) is ignored.
  GUEST_PATH = %r{\A/+w/+([A-Za-z0-9_-]+)}
  GUEST_PREFIX = %r{\A/+w/+}
  CODE_SEND_PATH = %r{\A/+w/+([A-Za-z0-9_-]+)/+login/*\z}
  CODE_VERIFY_PATH = %r{\A/+w/+[A-Za-z0-9_-]+/+login/+verify/*\z}
  # The old family links; removed together with the /i/ routes.
  LEGACY_PATH = %r{\A/+i/+([A-Za-z0-9_-]+)}
  LEGACY_PREFIX = %r{\A/+i/+}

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
    path = decoded_path.call(req)
    client_ip.call(req) if path.match?(GUEST_PREFIX) || path.match?(LEGACY_PREFIX)
  end

  # One invite link serves a whole family group, so the limit is generous.
  throttle("guest/token", limit: 300, period: 1.minute) do |req|
    decoded_path.call(req)[GUEST_PATH, 1]
  end

  throttle("guest/household_token", limit: 30, period: 1.minute) do |req|
    decoded_path.call(req)[LEGACY_PATH, 1]
  end

  # Every code costs money (SMS, WhatsApp), so sends are capped per IP and link.
  throttle("guest/code_send", limit: 10, period: 1.hour) do |req|
    next unless req.post?

    token = decoded_path.call(req)[CODE_SEND_PATH, 1]
    "#{client_ip.call(req)}:#{token}" if token
  end

  throttle("guest/code_verify", limit: 30, period: 10.minutes) do |req|
    client_ip.call(req) if req.post? && decoded_path.call(req).match?(CODE_VERIFY_PATH)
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

module ApplicationHelper
  # DEMO_MODE=true marks a free-tier demo deployment (see docs/deploy.md).
  def demo_mode?
    ENV["DEMO_MODE"] == "true"
  end

  # The event's map link, only when it is a plain http(s) url. Anything else
  # (javascript:, data:, garbage) is never rendered as a link.
  def safe_map_url(event)
    uri = URI.parse(event.map_url.to_s.strip)
    event.map_url.strip if uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    nil
  end

  # "February 12, 2027 - February 14, 2027", or one date for a one-day wedding.
  def wedding_date_range(wedding)
    first, last = [ wedding.starts_on, wedding.ends_on ].map { |date| l(date, format: :long) }
    first == last ? first : "#{first} – #{last}"
  end

  # The colour theme on <html>: Night unless the visitor picked Day with the
  # header toggle (remembered in a cookie, so the page never flashes).
  def theme_class
    cookies[:vd_theme] == "day" ? "theme-day" : "theme-night"
  end

  # Couple initials for the turning monogram: "Asha & Ravi" -> "A&R".
  def monogram(title)
    initials = title.to_s.split(/\s*(?:&|\+|\band\b|और)\s*/i).filter_map { |name| name.strip[0] }
    initials.first(2).join("&").upcase.presence || title.to_s.strip[0].to_s.upcase
  end

  # Absolute url for link previews, which are fetched by WhatsApp, not by a
  # browser on our host.
  def absolute_cover_image_url(wedding)
    config = Rails.configuration.x
    rails_blob_url(wedding.cover_image, host: config.app_host, protocol: config.app_protocol)
  end
end

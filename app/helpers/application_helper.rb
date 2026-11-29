module ApplicationHelper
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
    # Until a locale ships its own date formats, fall back to the default's.
    locale = I18n.exists?("date.formats.long") ? I18n.locale : I18n.default_locale
    first, last = [ wedding.starts_on, wedding.ends_on ].map { |date| l(date, format: :long, locale:) }
    first == last ? first : "#{first} – #{last}"
  end

  # Absolute url for link previews, which are fetched by WhatsApp, not by a
  # browser on our host.
  def absolute_cover_image_url(wedding)
    config = Rails.configuration.x
    rails_blob_url(wedding.cover_image, host: config.app_host, protocol: config.app_protocol)
  end
end

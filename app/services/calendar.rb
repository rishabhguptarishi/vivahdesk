# Shared wording for calendar entries (Google link and .ics).
module Calendar
  DEFAULT_DURATION = 3.hours

  def self.ends_at(event) = event.ends_at || event.starts_at + DEFAULT_DURATION

  def self.location(event) = [ event.venue_name, event.address ].compact_blank.join(", ")

  # Dress code and the wedding title; never the household link or guest data.
  def self.details(event)
    dress = I18n.t("calendar.dress_code", value: event.dress_code) if event.dress_code.present?
    [ dress, event.wedding.title ].compact.join("\n")
  end
end

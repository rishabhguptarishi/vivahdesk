module Calendar
  # The "Add to Google Calendar" link for one event. It only carries event
  # details (never a household link or guest data), and needs no Google account.
  module GoogleLink
    BASE = "https://calendar.google.com/calendar/render".freeze

    def self.for(event)
      wedding = event.wedding
      params = {
        action: "TEMPLATE",
        text: "#{event.name} — #{wedding.title}",
        dates: "#{stamp(event.starts_at)}/#{stamp(Calendar.ends_at(event))}",
        ctz: wedding.time_zone,
        location: Calendar.location(event),
        details: Calendar.details(event)
      }.compact_blank
      "#{BASE}?#{URI.encode_www_form(params)}"
    end

    def self.stamp(time) = time.utc.strftime("%Y%m%dT%H%M%SZ")
    private_class_method :stamp
  end
end

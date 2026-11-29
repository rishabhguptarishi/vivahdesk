module Calendar
  # One RFC 5545 calendar holding the given events. No guest or household data.
  class Ics
    CRLF = "\r\n".freeze
    MAX_OCTETS = 75
    PRODID = "-//Wedding Manager//Events//EN".freeze

    def self.for(wedding, events) = new(wedding, events).to_s

    def initialize(wedding, events)
      @wedding = wedding
      @events = events
    end

    def to_s
      stamp = format_time(Time.current)
      lines = [ "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:#{PRODID}", "CALSCALE:GREGORIAN" ]
      @events.each { |event| lines.concat(vevent(event, stamp)) }
      lines << "END:VCALENDAR"
      lines.flat_map { |line| fold(line) }.join(CRLF) + CRLF
    end

    private

    def vevent(event, stamp)
      lines = [ "BEGIN:VEVENT", "UID:event-#{event.id}@#{Rails.configuration.x.app_host}", "DTSTAMP:#{stamp}",
                "DTSTART:#{format_time(event.starts_at)}", "DTEND:#{format_time(Calendar.ends_at(event))}",
                "SUMMARY:#{escape("#{event.name} — #{@wedding.title}")}" ]
      location = Calendar.location(event)
      lines << "LOCATION:#{escape(location)}" if location.present?
      lines << "DESCRIPTION:#{escape(Calendar.details(event))}"
      lines << "END:VEVENT"
    end

    def format_time(time) = time.utc.strftime("%Y%m%dT%H%M%SZ")

    def escape(text)
      text.to_s.gsub(/\\|;|,|\r\n|\r|\n/) do |match|
        match.match?(/\r|\n/) ? "\\n" : "\\#{match}"
      end
    end

    # Lines over 75 octets continue on the next line after a single space,
    # which itself counts toward that line's 75. Never splits a character.
    def fold(line)
      return [ line ] if line.bytesize <= MAX_OCTETS

      lines = []
      current = +""
      line.each_char do |char|
        limit = lines.empty? ? MAX_OCTETS : MAX_OCTETS - 1
        if current.bytesize + char.bytesize > limit
          lines << (lines.empty? ? current : " #{current}")
          current = +""
        end
        current << char
      end
      lines << " #{current}" if lines.any?
      lines
    end
  end
end

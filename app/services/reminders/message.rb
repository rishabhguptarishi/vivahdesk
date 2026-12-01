module Reminders
  # The reminder text for one household: its language, the wedding's time zone.
  # When the event is on a different local day than the moment of sending, the
  # date is part of the text ("on 10 Feb at 6:00 PM").
  class Message
    attr_reader :locale

    def initialize(event, household, now: Time.current)
      @event = event
      @household = household
      @now = now
      @locale = I18n.available_locales.map(&:to_s).include?(household.locale) ? household.locale : "en"
    end

    def text
      I18n.with_locale(locale) do
        if venue
          I18n.t("reminders.message", event: @event.name, when: when_phrase, venue: venue)
        else
          I18n.t("reminders.message_without_venue", event: @event.name, when: when_phrase)
        end
      end
    end

    # Ordered values for the WhatsApp template: event, time, venue, invite link.
    # The time carries the date when the event is on another day.
    def template_params
      I18n.with_locale(locale) do
        [ @event.name, same_day? ? clock : "#{date}, #{clock}", venue.to_s, @household.wedding.invite_url ]
      end
    end

    private

    def venue = @event.venue_name.presence

    def zone = @event.wedding.time_zone

    def starts_local = @event.starts_at.in_time_zone(zone)

    def same_day? = starts_local.to_date == @now.in_time_zone(zone).to_date

    def when_phrase
      if same_day?
        I18n.t("reminders.when_same_day", time: clock)
      else
        I18n.t("reminders.when_other_day", date:, time: clock)
      end
    end

    # "6:00 PM" in English; "शाम 6:00 बजे" in Hindi (the phrase depends on the time of day).
    def clock
      time = I18n.l(starts_local, format: I18n.t("reminders.time_format"))
      I18n.t("reminders.clock.#{time_of_day}", time:)
    end

    def date = I18n.l(starts_local.to_date, format: I18n.t("reminders.date_format"))

    def time_of_day
      case starts_local.hour
      when 4..11 then "morning"
      when 12..15 then "afternoon"
      when 16..19 then "evening"
      else "night"
      end
    end
  end
end

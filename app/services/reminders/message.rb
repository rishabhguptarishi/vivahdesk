module Reminders
  # The reminder text for one household: its language, the wedding's time zone.
  class Message
    attr_reader :locale

    def initialize(event, household)
      @event = event
      @household = household
      @locale = I18n.available_locales.map(&:to_s).include?(household.locale) ? household.locale : "en"
    end

    def text
      I18n.with_locale(locale) do
        if venue
          I18n.t("reminders.message", event: @event.name, time: time, venue: venue)
        else
          I18n.t("reminders.message_without_venue", event: @event.name, time: time)
        end
      end
    end

    # Ordered values for the WhatsApp template: event, time, venue, guest link.
    def template_params = [ @event.name, time, venue.to_s, @household.guest_url ]

    private

    def venue = @event.venue_name.presence

    def time
      I18n.with_locale(locale) do
        I18n.l(@event.starts_at.in_time_zone(@event.wedding.time_zone), format: I18n.t("reminders.time_format"))
      end
    end
  end
end

module Reminders
  # Sends the event-start reminders that are due. Each (event, household, channel)
  # is claimed by inserting its event_reminders row first (unique index); only the
  # call that inserted the row sends, so overlapping runs and later edits of the
  # start time never cause a second reminder. A failed send is not retried.
  # Everything that could fail before sending (the message, the WhatsApp driver)
  # is prepared before a claim is made, so a misconfiguration never burns claims.
  # Returns the number of reminders actually delivered.
  class Dispatch
    def self.call(now: Time.current) = new(now).call

    def initialize(now)
      @now = now
      @sent = 0
    end

    def call
      @whatsapp = whatsapp_provider
      due_events.each do |event|
        attending_households(event.wedding).each do |household|
          remind(event, household)
        rescue StandardError => e
          Rails.logger.error("Reminder failed for event #{event.id} household #{household.id}: #{e.class}")
        end
      end
      @sent
    end

    private

    def due_events
      Event.joins(:wedding).merge(Wedding.kept).includes(:wedding)
           .where(visible_to_guests: true).where("events.remind_minutes_before > 0")
           .where("events.starts_at > ?", @now)
           .where("events.starts_at - (events.remind_minutes_before * interval '1 minute') <= ?", @now)
    end

    def attending_households(wedding)
      Household.kept.where(wedding_id: wedding.id, response: "attending").includes(:push_subscriptions)
    end

    # One driver instance for the whole run, or nil (logged once) when the
    # configured class cannot be loaded: the WhatsApp channel is then skipped.
    def whatsapp_provider
      Rails.configuration.x.whatsapp_provider.to_s.constantize.new
    rescue StandardError => e
      Rails.logger.error("Reminders: WhatsApp provider unavailable, skipping WhatsApp (#{e.class})")
      nil
    end

    def remind(event, household)
      message = Message.new(event, household, now: @now)
      text = message.text
      params = message.template_params
      remind_by_push(event, household, text) if Push.enabled? && household.push_subscriptions.any?
      remind_by_whatsapp(event, household, params, message.locale)
    end

    def remind_by_push(event, household, text)
      return unless claim(event, household, "push")

      household.push_subscriptions.each do |subscription|
        result = Push::Sender.deliver(subscription, title: event.name, body: text, url: household.wedding.invite_url)
        @sent += 1 if result == :sent
      end
    end

    def remind_by_whatsapp(event, household, params, locale)
      phone = household.main_contact&.phone.presence || household.phone.presence
      return unless @whatsapp && household.whatsapp_reminders && phone && claim(event, household, "whatsapp")

      sent = @whatsapp.send_template(to: phone, template: Rails.configuration.x.whatsapp_reminder_template, params:, locale:)
      @sent += 1 if sent
    end

    # True only for the call that inserted the row.
    def claim(event, household, channel)
      result = EventReminder.insert(
        { event_id: event.id, household_id: household.id, channel:, sent_at: @now },
        unique_by: :index_event_reminders_uniqueness
      )
      result.rows.any?
    end
  end
end

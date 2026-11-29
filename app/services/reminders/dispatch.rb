module Reminders
  # Sends the event-start reminders that are due. Each (event, household, channel)
  # is claimed by inserting its event_reminders row first (unique index); only the
  # call that inserted the row sends, so overlapping runs and later edits of the
  # start time never cause a second reminder. A failed send is not retried.
  class Dispatch
    def self.call(now: Time.current) = new(now).call

    def initialize(now)
      @now = now
      @sent = 0
    end

    def call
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

    def remind(event, household)
      message = Message.new(event, household)
      remind_by_push(event, household, message) if Push.enabled? && household.push_subscriptions.any?
      remind_by_whatsapp(event, household, message)
    end

    def remind_by_push(event, household, message)
      return unless claim(event, household, "push")

      household.push_subscriptions.each do |subscription|
        Push::Sender.deliver(subscription, title: event.name, body: message.text, url: household.guest_url)
        @sent += 1
      end
    end

    def remind_by_whatsapp(event, household, message)
      phone = household.main_contact&.phone.presence || household.phone.presence
      return unless household.whatsapp_reminders && phone && claim(event, household, "whatsapp")

      config = Rails.configuration.x
      config.whatsapp_provider.constantize.new.send_template(
        to: phone, template: config.whatsapp_reminder_template, params: message.template_params, locale: message.locale
      )
      @sent += 1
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

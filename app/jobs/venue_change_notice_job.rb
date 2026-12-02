# Tells the households that are coming that the wedding's venue address changed:
# a push to their devices and a WhatsApp template, plus a line in their history.
# Gets the new address as an argument: a later edit before the job runs must not change what families are told.
class VenueChangeNoticeJob < ApplicationJob
  queue_as :default

  def perform(wedding_id, event_ids, user_id, new_address)
    wedding = Wedding.kept.find_by(id: wedding_id)
    user = User.find_by(id: user_id)
    return unless wedding && user
    return unless wedding.events.where(id: event_ids, visible_to_guests: true).exists?

    whatsapp = whatsapp_provider
    actor = RsvpChange.actor_label(user)
    Household.kept.where(wedding_id: wedding.id, response: "attending").includes(:push_subscriptions).find_each do |household|
      notify(wedding, household, whatsapp, actor, new_address)
    rescue StandardError => e
      Rails.logger.error("Venue change notice failed for household #{household.id}: #{e.class}")
    end
  end

  private

  def notify(wedding, household, whatsapp, actor, address)
    locale = I18n.available_locales.map(&:to_s).include?(household.locale) ? household.locale : "en"
    link = wedding.invite_url
    RsvpChange.create!(wedding:, household:, kind: "venue_changed", new_value: address, actor_label: actor)
    push(wedding, household, locale, link, address)
    whatsapp_message(wedding, household, whatsapp, locale, link, address)
  end

  def push(wedding, household, locale, link, address)
    return unless Push.enabled?

    title, body = I18n.with_locale(locale) do
      [ I18n.t("venue_change.push_title"),
        I18n.t("venue_change.message", wedding: wedding.title, address:, link:) ]
    end
    household.push_subscriptions.each { |subscription| Push::Sender.deliver(subscription, title:, body:, url: link) }
  end

  def whatsapp_message(wedding, household, whatsapp, locale, link, address)
    phone = household.main_contact&.phone.presence || household.phone.presence
    return unless whatsapp && household.whatsapp_reminders && phone

    whatsapp.send_template(to: phone, template: Rails.configuration.x.whatsapp_venue_change_template,
                           params: [ wedding.title, address, link ], locale:)
  end

  def whatsapp_provider
    Rails.configuration.x.whatsapp_provider.to_s.constantize.new
  rescue StandardError => e
    Rails.logger.error("Venue change: WhatsApp provider unavailable, skipping WhatsApp (#{e.class})")
    nil
  end
end

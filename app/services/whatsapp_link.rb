# Builds the free click-to-chat link an organizer opens from their own WhatsApp
# to share the wedding's one invite link. It has no recipient: the organizer
# picks the chat.
class WhatsappLink
  PLACEHOLDERS = %w[household wedding link].freeze

  def self.invite(wedding) = new(wedding).url

  def initialize(wedding)
    @wedding = wedding
  end

  def url
    "https://wa.me/?text=#{ERB::Util.url_encode(message)}"
  end

  private

  attr_reader :wedding

  # {wedding} and {link} are filled in one pass, so a value that happens to
  # contain a placeholder is never expanded again. {household} is left over
  # from older templates and is removed; each line is squished so the gap it
  # leaves is not visible. Anything else in braces is left as written.
  def message
    values = { "household" => "", "wedding" => wedding.title, "link" => wedding.invite_url }
    template.gsub(/\{(#{PLACEHOLDERS.join('|')})\}/) { values.fetch(Regexp.last_match(1)) }
        .lines.map(&:squish).join("\n").strip
  end

  def template
    wedding.whatsapp_template.presence || I18n.t("whatsapp.default_template", locale: locale)
  end

  def locale
    wedding.default_locale.presence_in(I18n.available_locales.map(&:to_s)) || I18n.default_locale
  end
end

# Builds the free click-to-chat link an organizer opens from their own WhatsApp.
class WhatsappLink
  PLACEHOLDERS = %w[household wedding link].freeze

  def self.build(household:) = new(household).url

  def initialize(household)
    @household = household
  end

  def url
    "https://wa.me/#{digits}?text=#{ERB::Util.url_encode(message)}"
  end

  private

  attr_reader :household

  def digits = household.phone.to_s.delete("^0-9")

  def wedding = household.wedding

  # {household}, {wedding} and {link} are filled in one pass, so a value that
  # happens to contain a placeholder is never expanded again. Anything else
  # in braces is left as written.
  def message
    values = { "household" => household.name, "wedding" => wedding.title, "link" => household.guest_url }
    template.gsub(/\{(#{PLACEHOLDERS.join('|')})\}/) { values.fetch(Regexp.last_match(1)) }
  end

  def template
    wedding.whatsapp_template.presence || I18n.t("whatsapp.default_template", locale: locale)
  end

  def locale
    household.locale.presence_in(I18n.available_locales.map(&:to_s)) || I18n.default_locale
  end
end

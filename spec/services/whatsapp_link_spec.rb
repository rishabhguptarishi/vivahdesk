require "rails_helper"

RSpec.describe WhatsappLink do
  let(:wedding) { create(:wedding, title: "Asha & Ravi", default_locale: "en") }

  def message_of(url) = Rack::Utils.parse_query(URI(url).query).fetch("text")

  describe ".invite" do
    it "shares the invite link without a recipient" do
      wedding.update!(whatsapp_template: "Join {wedding}: {link} {household}")
      url = described_class.invite(wedding)
      expect(url).to start_with("https://wa.me/?text=")
      expect(CGI.unescape(url.split("text=").last)).to eq("Join Asha & Ravi: #{wedding.invite_url}")
    end

    it "uses the wedding's language for the default message" do
      wedding.update!(default_locale: "hi")
      text = message_of(described_class.invite(wedding))
      expect(text).to eq(I18n.t("whatsapp.default_template", locale: :hi)
        .gsub("{wedding}", "Asha & Ravi").gsub("{link}", wedding.invite_url))
      expect(text).to match(/\p{Devanagari}/)
    end

    it "fills placeholders in a custom template and leaves unknown ones alone" do
      wedding.update!(whatsapp_template: "Hi! {wedding}: {link} {nope}")
      expect(message_of(described_class.invite(wedding))).to eq("Hi! Asha & Ravi: #{wedding.invite_url} {nope}")
    end

    it "falls back to the default when the template is blank" do
      wedding.update!(whatsapp_template: "  ")
      expect(message_of(described_class.invite(wedding))).to include("Asha & Ravi", wedding.invite_url)
    end

    it "never leaves a {household} placeholder in the default message" do
      expect(message_of(described_class.invite(wedding))).not_to include("{")
    end
  end
end

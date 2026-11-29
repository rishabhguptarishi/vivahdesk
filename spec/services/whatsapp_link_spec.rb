require "rails_helper"

RSpec.describe WhatsappLink do
  let(:wedding) { create(:wedding, title: "Asha & Ravi", default_locale: "en") }
  let(:household) { create(:household, wedding: wedding, name: "Sharma family", phone: "98765 43210") }

  def message_of(url) = Rack::Utils.parse_query(URI(url).query).fetch("text")

  describe ".build" do
    it "links to the household's number with the encoded message" do
      url = described_class.build(household: household)
      expect(url).to start_with("https://wa.me/919876543210?text=")
      expect(url).to include("Sharma%20family")
      expect(url).not_to include("+")
      expect(message_of(url)).to include("Sharma family", "Asha & Ravi", household.guest_url)
    end

    it "uses the household's locale for the default message" do
      household.update!(locale: "hi")
      text = message_of(described_class.build(household: household))
      expect(text).to eq(I18n.t("whatsapp.default_template", locale: :hi)
        .gsub("{household}", "Sharma family").gsub("{wedding}", "Asha & Ravi").gsub("{link}", household.guest_url))
      expect(text).to match(/\p{Devanagari}/)
    end

    it "fills placeholders in a custom template and leaves unknown ones alone" do
      wedding.update!(whatsapp_template: "Hi {household}! {wedding}: {link} {nope}")
      text = message_of(described_class.build(household: household))
      expect(text).to eq("Hi Sharma family! Asha & Ravi: #{household.guest_url} {nope}")
    end

    it "falls back to the default when the template is blank" do
      wedding.update!(whatsapp_template: "  ")
      expect(message_of(described_class.build(household: household))).to include("Sharma family")
    end

    it "omits the number when the household has no phone" do
      household.update!(phone: nil)
      expect(described_class.build(household: household)).to start_with("https://wa.me/?text=")
    end

    it "encodes Hindi household names" do
      household.update!(name: "शर्मा परिवार")
      url = described_class.build(household: household)
      expect(url).to include(ERB::Util.url_encode("शर्मा परिवार"))
      expect(message_of(url)).to include("शर्मा परिवार")
    end
  end
end

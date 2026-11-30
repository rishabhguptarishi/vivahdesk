require "rails_helper"

RSpec.describe "WhatsApp settings in the environment files" do
  Dir[Rails.root.join("config/environments/*.rb")].each do |file|
    it "#{File.basename(file)} falls back when the env values are blank, not only when unset" do
      source = File.read(file)
      next unless source.include?("whatsapp_provider")

      expect(source).to include('ENV["WHATSAPP_PROVIDER"].presence || "Whatsapp::LogOnly"')
      expect(source).to include('ENV["WHATSAPP_REMINDER_TEMPLATE"].presence || "event_reminder"')
      expect(source).not_to match(/ENV\.fetch\("WHATSAPP_/)
    end
  end
end

require "rails_helper"

RSpec.describe Otp::LogSender do
  it "offers both channels" do
    expect(described_class.new.channels).to eq(%i[whatsapp sms])
  end

  it "records deliveries for tests" do
    described_class.new.deliver(phone: "+919876543210", code: "123456", channel: :whatsapp, wedding_title: "W", locale: "en")
    expect(described_class.deliveries.last).to eq(phone: "+919876543210", code: "123456", channel: :whatsapp, locale: "en")
    described_class.clear
    expect(described_class.deliveries).to be_empty
  end

  it "keeps the code and full number out of the log in test" do
    io = StringIO.new
    allow(Rails).to receive(:logger).and_return(Logger.new(io))
    described_class.new.deliver(phone: "+919876543210", code: "123456", channel: :sms, wedding_title: "W", locale: "en")
    expect(io.string).to include("[otp] sms to ******3210")
    expect(io.string).not_to include("123456")
  end

  it "logs the code in development only" do
    io = StringIO.new
    allow(Rails).to receive(:logger).and_return(Logger.new(io))
    allow(Rails.env).to receive(:development?).and_return(true)
    described_class.new.deliver(phone: "+919876543210", code: "123456", channel: :sms, wedding_title: "W", locale: "en")
    expect(io.string).to include("code=123456")
  end
end

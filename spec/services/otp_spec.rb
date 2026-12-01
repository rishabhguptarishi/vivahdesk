require "rails_helper"

RSpec.describe Otp do
  it "builds the configured sender" do
    expect(described_class.sender).to be_a(Otp::LogSender)
  end

  it "follows a swapped config" do
    allow(Rails.configuration.x).to receive(:otp_sender).and_return("Otp::Msg91Sender")
    expect(described_class.sender).to be_a(Otp::Msg91Sender)
  end

  it "has an interface that must be implemented" do
    expect { Otp::Sender.new.deliver(phone: "+91", code: "1", channel: :sms, wedding_title: "x", locale: "en") }.to raise_error(NotImplementedError)
    expect { Otp::Sender.new.channels }.to raise_error(NotImplementedError)
  end
end

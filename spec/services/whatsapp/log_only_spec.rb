require "rails_helper"

RSpec.describe Whatsapp::LogOnly do
  it "logs only the last four digits, the template and the locale" do
    io = StringIO.new
    allow(Rails).to receive(:logger).and_return(Logger.new(io))
    described_class.new.send_template(to: "+919876543210", template: "event_reminder",
                                      params: [ "Sangeet", "7:00 PM", "Hall", "https://x/i/secrettoken" ], locale: "hi")
    expect(io.string).to include("[whatsapp] to=******3210 template=event_reminder locale=hi")
    expect(io.string).not_to include("919876543210", "9876", "Sangeet", "secrettoken")
  end
end

RSpec.describe Whatsapp::Provider do
  it "is an interface" do
    expect { described_class.new.send_template(to: "+1", template: "t", params: [], locale: "en") }.to raise_error(NotImplementedError)
  end
end

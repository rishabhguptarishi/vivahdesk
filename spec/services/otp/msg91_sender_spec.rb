require "rails_helper"

RSpec.describe Otp::Msg91Sender do
  let(:env) do
    { "MSG91_AUTH_KEY" => "k", "MSG91_SMS_TEMPLATE_ID" => "t1",
      "MSG91_WHATSAPP_NUMBER" => "919000000000", "MSG91_WHATSAPP_TEMPLATE" => "login_code" }
  end
  let(:calls) { [] }
  let(:transport) { ->(uri, body, headers) { calls << [ uri.to_s, JSON.parse(body), headers ]; [ 200, '{"type":"success"}' ] } }
  subject(:sender) { described_class.new(env:, transport:) }

  it "lists only configured channels" do
    expect(sender.channels).to eq(%i[whatsapp sms])
    expect(described_class.new(env: env.except("MSG91_WHATSAPP_TEMPLATE"), transport:).channels).to eq(%i[sms])
    expect(described_class.new(env: {}, transport:).channels).to eq([])
  end

  it "sends an SMS through the flow API" do
    sender.deliver(phone: "+919876543210", code: "123456", channel: :sms, wedding_title: "Asha & Ravi", locale: "en")
    uri, body, headers = calls.last
    expect(uri).to eq("https://control.msg91.com/api/v5/flow")
    expect(headers).to include("authkey" => "k")
    expect(body).to include("template_id" => "t1", "short_url" => "0")
    expect(body).not_to have_key("sender")
    expect(body["recipients"].first).to include("mobiles" => "919876543210", "code" => "123456", "wedding" => "Asha & Ravi")
  end

  it "sends WhatsApp through the template API" do
    sender.deliver(phone: "+919876543210", code: "123456", channel: :whatsapp, wedding_title: "Asha & Ravi", locale: "hi")
    uri, body, = calls.last
    expect(uri).to eq("https://api.msg91.com/api/v5/whatsapp/whatsapp-outbound-message/bulk/")
    expect(body).to include("integrated_number" => "919000000000", "content_type" => "template")
    template = body.dig("payload", "template")
    expect(template["name"]).to eq("login_code")
    expect(template["language"]).to eq("code" => "hi", "policy" => "deterministic")
    expect(template["to_and_components"]).to eq([ {
      "to" => [ "919876543210" ],
      "components" => { "body_1" => { "type" => "text", "value" => "123456" },
                        "button_1" => { "subtype" => "url", "type" => "text", "value" => "123456" } }
    } ])
  end

  it "uses English for any locale other than hi" do
    sender.deliver(phone: "+919876543210", code: "123456", channel: :whatsapp, wedding_title: "W", locale: "fr")
    expect(calls.last[1].dig("payload", "template", "language", "code")).to eq("en")
  end

  it "raises DeliveryError on a provider error, error body or timeout" do
    args = { phone: "+919876543210", code: "1", channel: :sms, wedding_title: "x", locale: "en" }
    [ ->(*) { [ 400, '{"type":"error"}' ] }, ->(*) { [ 200, '{"type":"error","message":"bad"}' ] },
      ->(*) { raise Net::ReadTimeout }, ->(*) { raise SocketError } ].each do |t|
      expect { described_class.new(env:, transport: t).deliver(**args) }.to raise_error(Otp::DeliveryError)
    end
  end

  it "raises DeliveryError for an unconfigured channel" do
    s = described_class.new(env: {}, transport:)
    expect { s.deliver(phone: "+919876543210", code: "1", channel: :sms, wedding_title: "x", locale: "en") }.to raise_error(Otp::DeliveryError)
    expect(calls).to be_empty
  end

  it "never logs the code or the full number" do
    io = StringIO.new
    allow(Rails).to receive(:logger).and_return(Logger.new(io))
    sender.deliver(phone: "+919876543210", code: "123456", channel: :sms, wedding_title: "x", locale: "en")
    failing = described_class.new(env:, transport: ->(*) { [ 500, '{"type":"error","code":"123456"}' ] })
    expect { failing.deliver(phone: "+919876543210", code: "123456", channel: :sms, wedding_title: "x", locale: "en") }.to raise_error(Otp::DeliveryError)
    expect(io.string).not_to include("123456", "9876543210")
  end
end

require "rails_helper"

RSpec.describe Push::Sender do
  let(:household) { create(:household) }
  let!(:subscription) do
    PushSubscription.create!(household:, endpoint: "https://fcm.googleapis.com/fcm/send/abc", p256dh: "p" * 87, auth: "a" * 22, locale: "en")
  end
  let(:response) { instance_double(Net::HTTPResponse, body: "", code: "410", inspect: "resp") }

  before do
    allow(Rails.configuration.x).to receive(:vapid).and_return({ public_key: "pub", private_key: "priv", subject: "mailto:a@example.com" })
  end

  def deliver = described_class.deliver(subscription, title: "Sangeet", body: "Starts soon", url: "/i/sometoken")

  it "sends the payload with VAPID and returns :sent" do
    expect(WebPush).to receive(:payload_send).with(
      hash_including(endpoint: subscription.endpoint, p256dh: subscription.p256dh, auth: subscription.auth,
                     vapid: { subject: "mailto:a@example.com", public_key: "pub", private_key: "priv" },
                     open_timeout: 5, read_timeout: 5)
    ) do |args|
      expect(JSON.parse(args[:message])).to eq("title" => "Sangeet", "body" => "Starts soon", "data" => { "url" => "/i/sometoken" })
    end
    expect(deliver).to eq(:sent)
    expect(PushSubscription.count).to eq(1)
  end

  it "returns :gone and deletes the row on 410" do
    allow(WebPush).to receive(:payload_send).and_raise(WebPush::ExpiredSubscription.new(response, "fcm.googleapis.com"))
    expect(deliver).to eq(:gone)
    expect(PushSubscription.count).to eq(0)
  end

  it "returns :gone and deletes the row on 404" do
    allow(WebPush).to receive(:payload_send).and_raise(WebPush::InvalidSubscription.new(response, "fcm.googleapis.com"))
    expect(deliver).to eq(:gone)
    expect(PushSubscription.count).to eq(0)
  end

  it "returns :failed and keeps the row on other errors" do
    allow(WebPush).to receive(:payload_send).and_raise(WebPush::PushServiceError.new(response, "fcm.googleapis.com"))
    expect(deliver).to eq(:failed)
    allow(WebPush).to receive(:payload_send).and_raise(Errno::ECONNRESET)
    expect(deliver).to eq(:failed)
    expect(PushSubscription.count).to eq(1)
  end

  it "does not call the network for a stored endpoint that is no longer allowed" do
    subscription.update_columns(endpoint: "https://169.254.169.254/latest")
    expect(WebPush).not_to receive(:payload_send)
    expect(deliver).to eq(:failed)
    expect(PushSubscription.count).to eq(1)
  end

  it "returns :failed without calling the network when VAPID is not configured" do
    allow(Rails.configuration.x).to receive(:vapid).and_return({})
    expect(WebPush).not_to receive(:payload_send)
    expect(deliver).to eq(:failed)
  end
end

RSpec.describe Push do
  it "is enabled only when all three VAPID values are present" do
    full = { public_key: "a", private_key: "b", subject: "mailto:x@example.com" }
    allow(Rails.configuration.x).to receive(:vapid).and_return(full)
    expect(Push.enabled?).to be(true)
    allow(Rails.configuration.x).to receive(:vapid).and_return(full.merge(subject: ""))
    expect(Push.enabled?).to be(false)
    allow(Rails.configuration.x).to receive(:vapid).and_return({})
    expect(Push.enabled?).to be(false)
  end
end

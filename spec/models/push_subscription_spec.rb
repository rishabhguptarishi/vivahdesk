require "rails_helper"

RSpec.describe PushSubscription do
  let(:household) { create(:household) }
  let(:attrs) do
    { household:, endpoint: "https://fcm.googleapis.com/fcm/send/abc", p256dh: "p" * 87, auth: "a" * 22, locale: "en" }
  end

  it "is valid with https endpoint and keys" do
    expect(described_class.new(attrs)).to be_valid
  end

  it "accepts only the browser push services" do
    %w[https://fcm.googleapis.com/fcm/send/x https://updates.push.services.mozilla.com/wpush/v2/x
       https://web.push.apple.com/x https://wns2-par02p.notify.windows.com/w/?token=x].each do |url|
      expect(described_class.new(attrs.merge(endpoint: url))).to be_valid, url
    end
    %w[https://10.0.0.1/x https://localhost/x https://fcm.googleapis.com:8443/x https://evil.example/x
       https://fcm.googleapis.com.evil.example/x https://push.example.com/abc https://push.apple.com/x
       https://evil.example/.push.apple.com https://user@fcm.googleapis.com/x https://[::1]/x
       https://evil.com%2f.push.apple.com/x https://evil.com%2f.notify.windows.com/x].each do |url|
      subscription = described_class.new(attrs.merge(endpoint: url))
      expect(subscription).not_to be_valid, url
      expect(subscription.errors[:endpoint]).to eq([ "is not a supported push service" ])
    end
  end

  it "keeps only the newest 10 subscriptions per household" do
    11.times { |i| described_class.create!(attrs.merge(endpoint: "https://fcm.googleapis.com/fcm/send/#{i}")) }
    expect(household.push_subscriptions.count).to eq(10)
    expect(household.push_subscriptions.pluck(:endpoint)).not_to include("https://fcm.googleapis.com/fcm/send/0")
  end

  it "keeps the 10-device cap when an endpoint moves to a household via update" do
    moving = described_class.create!(attrs.merge(household: create(:household), endpoint: "https://fcm.googleapis.com/fcm/send/mover"))
    10.times { |i| described_class.create!(attrs.merge(endpoint: "https://fcm.googleapis.com/fcm/send/#{i}")) }
    moving.update!(household:)
    expect(household.push_subscriptions.count).to eq(10)
    expect(household.push_subscriptions.pluck(:endpoint)).to include("https://fcm.googleapis.com/fcm/send/mover")
    expect(household.push_subscriptions.pluck(:endpoint)).not_to include("https://fcm.googleapis.com/fcm/send/0")
  end

  it "rejects a non-https endpoint" do
    expect(described_class.new(attrs.merge(endpoint: "http://fcm.googleapis.com/abc"))).not_to be_valid
    expect(described_class.new(attrs.merge(endpoint: "javascript:alert(1)"))).not_to be_valid
  end

  it "rejects an endpoint over 2000 characters" do
    expect(described_class.new(attrs.merge(endpoint: "https://fcm.googleapis.com/#{'a' * 2000}"))).not_to be_valid
  end

  it "requires keys of reasonable length" do
    expect(described_class.new(attrs.merge(p256dh: ""))).not_to be_valid
    expect(described_class.new(attrs.merge(auth: ""))).not_to be_valid
    expect(described_class.new(attrs.merge(p256dh: "p" * 300))).not_to be_valid
    expect(described_class.new(attrs.merge(auth: "a" * 100))).not_to be_valid
  end

  it "keeps endpoints unique" do
    described_class.create!(attrs)
    expect(described_class.new(attrs)).not_to be_valid
  end

  it "exposes only the endpoint host" do
    expect(described_class.new(attrs).endpoint_host).to eq("fcm.googleapis.com")
  end

  it "is deleted with its household" do
    described_class.create!(attrs)
    expect { household.destroy! }.to change(described_class, :count).by(-1)
  end

  it "is deleted when the household is discarded" do
    described_class.create!(attrs)
    other = described_class.create!(attrs.merge(household: create(:household), endpoint: "https://fcm.googleapis.com/fcm/send/other"))
    household.discard!
    expect(household.reload.discarded_at).to be_present
    expect(described_class.all).to contain_exactly(other)
  end
end

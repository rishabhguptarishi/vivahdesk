require "rails_helper"

RSpec.describe PushSubscription do
  let(:household) { create(:household) }
  let(:attrs) do
    { household:, endpoint: "https://push.example.com/abc", p256dh: "p" * 87, auth: "a" * 22, locale: "en" }
  end

  it "is valid with https endpoint and keys" do
    expect(described_class.new(attrs)).to be_valid
  end

  it "rejects a non-https endpoint" do
    expect(described_class.new(attrs.merge(endpoint: "http://push.example.com/abc"))).not_to be_valid
    expect(described_class.new(attrs.merge(endpoint: "javascript:alert(1)"))).not_to be_valid
  end

  it "rejects an endpoint over 2000 characters" do
    expect(described_class.new(attrs.merge(endpoint: "https://x.example/#{'a' * 2000}"))).not_to be_valid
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
    expect(described_class.new(attrs).endpoint_host).to eq("push.example.com")
  end

  it "is deleted with its household" do
    described_class.create!(attrs)
    expect { household.destroy! }.to change(described_class, :count).by(-1)
  end

  it "is deleted when the household is discarded" do
    described_class.create!(attrs)
    other = described_class.create!(attrs.merge(household: create(:household), endpoint: "https://push.example.com/other"))
    household.discard!
    expect(household.reload.discarded_at).to be_present
    expect(described_class.all).to contain_exactly(other)
  end
end

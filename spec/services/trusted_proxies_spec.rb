require "rails_helper"

RSpec.describe TrustedProxies do
  it "parses a comma-separated list of IPs and ranges, ignoring blanks" do
    nets = described_class.parse(" 203.0.113.0/24, 2001:db8::1 ,, ")
    expect(nets.map(&:to_s)).to eq([ "203.0.113.0", "2001:db8::1" ])
    expect(described_class.parse(nil)).to eq([])
  end

  it "raises on a malformed entry so a typo fails loudly at boot" do
    expect { described_class.parse("not-an-ip") }.to raise_error(IPAddr::Error)
  end

  describe ".ip_filter" do
    let(:base) { ->(ip) { ip == "10.0.0.1" } }
    let(:filter) { described_class.ip_filter(described_class.parse("203.0.113.0/24"), base) }

    it "trusts the base list and the extra networks only" do
      expect(filter.call("10.0.0.1")).to be(true)
      expect(filter.call("203.0.113.77")).to be(true)
      expect(filter.call("198.51.100.9")).to be(false)
      expect(filter.call("garbage")).to be(false)
    end
  end
end

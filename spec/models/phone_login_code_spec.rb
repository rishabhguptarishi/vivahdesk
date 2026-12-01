require "rails_helper"

RSpec.describe PhoneLoginCode, type: :model do
  let(:wedding) { create(:wedding) }
  let(:phone) { "9876543210" }

  # The test cache is a null store, so the issue counter needs a real one.
  around do |example|
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    example.run
  ensure
    Rails.cache = original
  end

  it "verifies a code once, whatever the number's format" do
    code = described_class.issue_for(wedding:, phone: "98765 43210")
    expect(code).to match(/\A\d{6}\z/)
    expect(described_class.verify(wedding:, phone: "+91 98765-43210", code:)).to be(true)
    expect(described_class.verify(wedding:, phone: "9876543210", code:)).to be(false)
  end

  it "stores the E.164 number" do
    described_class.issue_for(wedding:, phone: "098765 43210")
    expect(described_class.last.phone).to eq("+919876543210")
  end

  it "does not accept a code from another wedding" do
    code = described_class.issue_for(wedding:, phone:)
    expect(described_class.verify(wedding: create(:wedding), phone:, code:)).to be(false)
  end

  it "does not accept a code for another number" do
    code = described_class.issue_for(wedding:, phone:)
    expect(described_class.verify(wedding:, phone: "9876543211", code:)).to be(false)
  end

  it "locks a code after 5 wrong tries" do
    code = described_class.issue_for(wedding:, phone:)
    5.times { expect(described_class.verify(wedding:, phone:, code: "000000")).to be(false) }
    expect(described_class.verify(wedding:, phone:, code:)).to be(false)
  end

  it "expires after 10 minutes" do
    code = described_class.issue_for(wedding:, phone:)
    expect(described_class.last.expires_at).to be_within(5.seconds).of(10.minutes.from_now)
    travel 11.minutes do
      expect(described_class.verify(wedding:, phone:, code:)).to be(false)
    end
  end

  it "issues at most 3 codes per number in 10 minutes and accepts any of them" do
    codes = 3.times.map { described_class.issue_for(wedding:, phone:) }
    expect { expect(described_class.issue_for(wedding:, phone: "+91 98765 43210")).to be_nil }
      .not_to change(described_class, :count)
    expect(described_class.issue_for(wedding:, phone: "9876543211")).to be_present
    expect(described_class.verify(wedding:, phone:, code: codes.first)).to be(true)
  end

  it "voids every live code for the number on success" do
    codes = 2.times.map { described_class.issue_for(wedding:, phone:) }
    described_class.verify(wedding:, phone:, code: codes.last)
    expect(described_class.active.where(phone: "+919876543210")).to be_empty
    expect(described_class.verify(wedding:, phone:, code: codes.first)).to be(false)
  end

  it "counts wrong attempts per code" do
    2.times { described_class.issue_for(wedding:, phone:) }
    2.times { described_class.verify(wedding:, phone:, code: "000000") }
    expect(described_class.pluck(:attempts)).to eq([ 2, 2 ])
  end

  it "stores only a digest" do
    code = described_class.issue_for(wedding:, phone:)
    expect(described_class.last.attributes.values.map(&:to_s)).not_to include(code)
  end

  it "keys the counter on a digest, never the raw number" do
    described_class.issue_for(wedding:, phone:)
    keys = Rails.cache.instance_variable_get(:@data).keys
    expect(keys.join).to include("phone_code_issue:#{wedding.id}:")
    expect(keys.join).not_to include("98765")
  end

  it "does nothing for a blank or invalid number" do
    [ "", nil, "12345", "abc" ].each do |bad|
      expect { expect(described_class.issue_for(wedding:, phone: bad)).to be_nil }
        .not_to change(described_class, :count)
      expect(described_class.verify(wedding:, phone: bad, code: "123456")).to be(false)
    end
  end

  it "returns false for a blank code" do
    described_class.issue_for(wedding:, phone:)
    expect(described_class.verify(wedding:, phone:, code: "")).to be(false)
    expect(described_class.verify(wedding:, phone:, code: nil)).to be(false)
  end
end

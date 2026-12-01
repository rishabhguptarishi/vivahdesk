require "rails_helper"

RSpec.describe PhoneNumber do
  describe ".normalize" do
    [ "98765 43210", "+91-98765-43210", "09876543210" ].each do |raw|
      it "turns #{raw.inspect} into E.164" do
        expect(described_class.normalize(raw)).to eq("+919876543210")
      end
    end

    it "keeps numbers from other countries" do
      expect(described_class.normalize("+1 415 555 2671")).to eq("+14155552671")
    end

    it "returns nil for invalid numbers" do
      expect(described_class.normalize("12")).to be_nil
    end

    it "returns nil for blank input" do
      expect(described_class.normalize(nil)).to be_nil
      expect(described_class.normalize("  ")).to be_nil
    end
  end

  describe ".mask" do
    it "masks a number keeping the country code, first two and last three digits" do
      expect(described_class.mask("+919876543321")).to eq("+91 98•••••321")
    end

    it "returns an empty string for blank input" do
      expect(described_class.mask(nil)).to eq("")
      expect(described_class.mask("")).to eq("")
    end
  end
end

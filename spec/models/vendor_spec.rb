require "rails_helper"

RSpec.describe Vendor do
  let(:wedding) { create(:wedding) }

  def build_vendor(**attrs) = build(:vendor, wedding:, **attrs)

  def attach(vendor, content_type: "application/pdf", size: 10, name: "q.pdf")
    vendor.files.attach(io: StringIO.new("x" * size), filename: name, content_type:)
  end

  it "has a valid factory with defaults" do
    vendor = create(:vendor)
    expect(vendor).to be_persisted
    expect(vendor.status).to eq("considering")
    expect(vendor.side).to eq("both")
    expect(vendor.agreed_rupees).to be_nil
  end

  it "requires a name and a known category, status and side" do
    expect(build_vendor(name: "")).not_to be_valid
    expect(build_vendor(name: "x" * 101)).not_to be_valid
    expect(build_vendor(category: "spaceship")).not_to be_valid
    expect(build_vendor(status: "ghosted")).not_to be_valid
    expect(build_vendor(side: "cousin")).not_to be_valid
    expect(build_vendor(category: nil)).not_to be_valid
  end

  it "limits contact name and notes" do
    expect(build_vendor(contact_name: "x" * 101)).not_to be_valid
    expect(build_vendor(notes: "x" * 2001)).not_to be_valid
    expect(build_vendor(notes: "x" * 2000)).to be_valid
  end

  it "rejects an agreed amount of 0, a negative or above Planning::MAX_RUPEES" do
    expect(build_vendor(agreed_rupees: 0)).not_to be_valid
    expect(build_vendor(agreed_rupees: -5)).not_to be_valid
    expect(build_vendor(agreed_rupees: Planning::MAX_RUPEES + 1)).not_to be_valid
    expect(build_vendor(agreed_rupees: Planning::MAX_RUPEES)).to be_valid
  end

  it "allows no agreed amount" do
    expect(build_vendor(agreed_rupees: nil)).to be_valid
  end

  it "normalises the phone to E.164" do
    vendor = build_vendor(phone: "98765 43210")
    vendor.valid?
    expect(vendor.phone).to eq("+919876543210")
    expect(build_vendor(phone: "abc")).not_to be_valid
  end

  describe "files" do
    it "accepts a PDF" do
      vendor = build_vendor
      attach(vendor)
      expect(vendor).to be_valid
    end

    it "rejects a file that is not PDF/JPEG/PNG/WebP" do
      vendor = build_vendor
      attach(vendor, content_type: "text/plain", name: "a.txt")
      expect(vendor).not_to be_valid
      expect(vendor.errors.of_kind?(:files, :content_type)).to be(true)
    end

    it "rejects a file over 10 MB" do
      vendor = build_vendor
      attach(vendor, size: 10.megabytes + 1)
      expect(vendor).not_to be_valid
      expect(vendor.errors.of_kind?(:files, :too_large)).to be(true)
    end

    it "rejects an 11th file" do
      vendor = build_vendor
      Vendor::MAX_FILES.times { |i| attach(vendor, name: "f#{i}.pdf") }
      expect(vendor).to be_valid
      attach(vendor, name: "extra.pdf")
      expect(vendor).not_to be_valid
      expect(vendor.errors.of_kind?(:files, :too_many)).to be(true)
    end
  end

  describe "events" do
    let(:vendor) { create(:vendor, wedding:) }

    it "links events of its own wedding" do
      event = create(:event, wedding:)
      vendor.events << event
      expect(vendor.reload.events).to eq([ event ])
    end

    it "does not link an event of another wedding" do
      link = VendorEvent.new(vendor:, event: create(:event))
      expect(link).not_to be_valid
      expect(link.errors.of_kind?(:event, :not_in_wedding)).to be(true)
    end

    it "does not link the same event twice" do
      event = create(:event, wedding:)
      vendor.events << event
      expect(VendorEvent.new(vendor:, event:)).not_to be_valid
    end

    it "drops the link, not the event, when the vendor is destroyed" do
      event = create(:event, wedding:)
      vendor.events << event
      vendor.destroy
      expect(Event.exists?(event.id)).to be(true)
      expect(VendorEvent.count).to eq(0)
    end

    it "drops the link when the event is deleted" do
      event = create(:event, wedding:)
      vendor.events << event
      event.destroy
      expect(VendorEvent.count).to eq(0)
      expect(Vendor.exists?(vendor.id)).to be(true)
    end
  end
end

require "rails_helper"

RSpec.describe Wedding, type: :model do
  subject(:wedding) { build(:wedding) }

  it "is valid with defaults" do
    expect(wedding).to be_valid
    expect(wedding.time_zone).to eq("Asia/Kolkata")
    expect(wedding.default_locale).to eq("en")
  end

  it "rejects an unknown time zone" do
    wedding.time_zone = "Mars/Olympus"
    expect(wedding).not_to be_valid
  end

  it "rejects an unavailable default locale" do
    wedding.default_locale = "xx"
    expect(wedding).not_to be_valid
  end

  it "requires ends_on on or after starts_on" do
    wedding.ends_on = wedding.starts_on - 1
    expect(wedding).not_to be_valid
    wedding.ends_on = wedding.starts_on
    expect(wedding).to be_valid
  end

  describe "slug" do
    it "is generated on create from the title with a random suffix" do
      wedding.title = "Asha & Ravi"
      wedding.save!
      expect(wedding.slug).to match(/\Aasha-ravi-[a-z0-9]{6}\z/)
    end

    it "does not change on update" do
      wedding.save!
      slug = wedding.slug
      wedding.update!(title: "Something else")
      expect(wedding.reload.slug).to eq(slug)
    end
  end

  describe ".kept" do
    it "excludes discarded weddings" do
      kept = create(:wedding)
      create(:wedding, discarded_at: Time.current)
      expect(Wedding.kept).to contain_exactly(kept)
    end
  end

  describe "#side_label" do
    it "returns translated defaults" do
      expect(wedding.side_label(:bride)).to eq("Bride's side")
      expect(wedding.side_label(:groom)).to eq("Groom's side")
      expect(wedding.side_label(:both)).to eq("Both sides")
    end

    it "returns custom labels when set" do
      wedding.bride_side_label = "Sharma family"
      expect(wedding.side_label(:bride)).to eq("Sharma family")
      expect(wedding.side_label(:groom)).to eq("Groom's side")
    end
  end

  describe "RSVP deadline" do
    before { wedding.rsvp_deadline_on = Date.new(2027, 2, 10) }

    it "is the end of that date in the wedding time zone" do
      expect(wedding.deadline_at).to eq(Time.utc(2027, 2, 10, 23, 59, 59) - 5.5.hours)
      expect(wedding.deadline_at.iso8601).to eq("2027-02-10T23:59:59+05:30")
    end

    it "is open one second before and closed one second after" do
      travel_to(wedding.deadline_at - 1.second) { expect(wedding).to be_rsvp_open }
      travel_to(wedding.deadline_at + 1.second) { expect(wedding).not_to be_rsvp_open }
    end

    it "is nil and open without a deadline" do
      wedding.rsvp_deadline_on = nil
      expect(wedding.deadline_at).to be_nil
      expect(wedding).to be_rsvp_open
    end
  end

  describe "RSVP deadline rules" do
    it "allows a deadline on or before the start date, or none" do
      expect(build(:wedding, rsvp_deadline_on: Date.new(2027, 2, 12))).to be_valid
      expect(build(:wedding, rsvp_deadline_on: Date.new(2027, 1, 31))).to be_valid
      expect(build(:wedding, rsvp_deadline_on: nil)).to be_valid
    end

    it "allows a past date, which closes replies" do
      expect(build(:wedding, rsvp_deadline_on: Date.new(2020, 1, 1))).to be_valid
    end

    it "refuses a deadline after the start date" do
      wedding = build(:wedding, rsvp_deadline_on: Date.new(2027, 2, 13))
      expect(wedding).not_to be_valid
      expect(wedding.errors.of_kind?(:rsvp_deadline_on, :on_or_before_start)).to be(true)
    end
  end

  describe "cover image" do
    it "accepts a JPG, PNG or WebP up to 10 MB" do
      wedding.cover_image.attach(io: StringIO.new("img"), filename: "c.webp", content_type: "image/webp")
      expect(wedding).to be_valid
    end

    it "refuses other file types" do
      wedding.cover_image.attach(io: StringIO.new("%PDF"), filename: "c.pdf", content_type: "application/pdf")
      expect(wedding).not_to be_valid
      expect(wedding.errors.of_kind?(:cover_image, :content_type)).to be(true)
    end

    it "refuses a file over 10 MB" do
      wedding.cover_image.attach(io: StringIO.new("x" * (10.megabytes + 1)), filename: "c.jpg", content_type: "image/jpeg")
      expect(wedding).not_to be_valid
      expect(wedding.errors.of_kind?(:cover_image, :too_large)).to be(true)
    end
  end

  it "limits the WhatsApp template to 1000 characters" do
    expect(build(:wedding, whatsapp_template: "a" * 1000)).to be_valid
    expect(build(:wedding, whatsapp_template: "a" * 1001)).not_to be_valid
  end

  describe "invite token" do
    it "gets an unguessable invite token on create and can regenerate it" do
      wedding = create(:wedding)
      old = wedding.invite_token
      expect(old.length).to be >= 22
      wedding.regenerate_invite_token!
      expect(wedding.reload.invite_token).not_to eq(old)
      expect(wedding.invite_url).to eq("http://www.example.com/w/#{wedding.invite_token}")
    end

    it "ignores an assigned token" do
      expect(create(:wedding, invite_token: "chosen").invite_token).not_to eq("chosen")
    end
  end

  describe "address" do
    let(:record) { create(:wedding, address: "Old Fort, Jaipur", place_id: "old") }

    it "cleans whitespace on each line and keeps line breaks" do
      record.update!(address: "  Old\u00A0Fort,\r\n\r\n Jaipur \t")
      expect(record.reload.address).to eq("Old Fort,\nJaipur")
    end

    it "stores a blank address as nil" do
      record.update!(address: " \r\n ")
      expect(record.reload.address).to be_nil
    end

    it "clears the place id when the address changes without a new place id" do
      record.update!(address: "New Palace, Jaipur")
      expect(record.reload.place_id).to be_nil
    end

    it "keeps a place id that arrives with the new address" do
      record.update!(address: "New Palace, Jaipur", place_id: "new")
      expect(record.reload.place_id).to eq("new")
    end

    it "keeps the place id when the address did not change" do
      record.update!(address: "Old  Fort, Jaipur ")
      expect(record.reload.place_id).to eq("old")
    end
  end
end

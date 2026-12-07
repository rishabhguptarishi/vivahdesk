require "rails_helper"

RSpec.describe Event do
  let(:wedding) { create(:wedding) }

  it "deleting an event keeps linked vendors, payments and tasks and clears the link" do
    event = create(:event, wedding:)
    vendor = create(:vendor, wedding:)
    VendorEvent.create!(vendor:, event:)
    payment = create(:payment, wedding:, event:)
    task = create(:checklist_task, wedding:, event:)

    expect { event.destroy! }.not_to raise_error

    expect(Vendor.exists?(vendor.id)).to be(true)
    expect(VendorEvent.where(vendor_id: vendor.id)).to be_empty
    expect(payment.reload.event_id).to be_nil
    expect(task.reload.event_id).to be_nil
  end

  it "requires name and starts_at" do
    event = wedding.events.build
    expect(event).not_to be_valid
    expect(event.errors).to include(:name, :starts_at)
  end

  it "caps remind_minutes_before at one week" do
    expect(build(:event, remind_minutes_before: 10_080)).to be_valid
    event = build(:event, remind_minutes_before: 10_081)
    expect(event).not_to be_valid
    expect(event.errors[:remind_minutes_before]).to be_present
    expect(build(:event, remind_minutes_before: -1)).not_to be_valid
  end

  it "requires ends_at not before starts_at" do
    event = build(:event, wedding: wedding, ends_at: Time.utc(2027, 2, 10, 12, 0))
    expect(event).not_to be_valid
    expect(event.errors).to include(:ends_at)
    event.ends_at = event.starts_at
    expect(event).to be_valid
  end

  it "rejects an unknown kind and defaults visible_to_guests to true" do
    expect(wedding.events.build(kind: "bogus", name: "x", starts_at: Time.current)).not_to be_valid
    expect(wedding.events.build.visible_to_guests).to be(true)
  end

  it "assigns max+1 positions per wedding" do
    a = create(:event, wedding: wedding)
    b = create(:event, wedding: wedding)
    other = create(:event)
    expect([ a.position, b.position, other.position ]).to eq([ 1, 2, 1 ])
    expect(wedding.events.pluck(:id)).to eq([ a.id, b.id ])
  end

  describe "#move_to" do
    let!(:events) { create_list(:event, 4, wedding: wedding) }

    it "reorders without gaps" do
      events[3].move_to(1)
      expect(wedding.events.reload.map(&:id)).to eq([ events[3], events[0], events[1], events[2] ].map(&:id))
      expect(wedding.events.pluck(:position)).to eq([ 1, 2, 3, 4 ])
      events[0].reload.move_to(4)
      expect(wedding.events.reload.last).to eq(events[0])
      expect(wedding.events.pluck(:position)).to eq([ 1, 2, 3, 4 ])
    end

    it "clamps out-of-range positions" do
      events[0].move_to(99)
      expect(events[0].reload.position).to eq(4)
      events[0].move_to(0)
      expect(events[0].reload.position).to eq(1)
    end
  end

  it "closes the gap when destroyed" do
    events = create_list(:event, 3, wedding: wedding)
    events[1].destroy
    expect(wedding.events.pluck(:position)).to eq([ 1, 2 ])
  end

  it "duplicates as an unsaved hidden copy" do
    event = create(:event, wedding: wedding, name: "Haldi", venue_name: "Garden")
    copy = event.duplicate
    expect(copy).to be_new_record
    expect(copy).to have_attributes(name: "Haldi (copy)", visible_to_guests: false, venue_name: "Garden", wedding: wedding)
    expect(copy.save).to be(true)
    expect(copy.position).to eq(2)
  end

  describe "#local_starts_on" do
    let(:instant) { Time.utc(2027, 2, 9, 17, 30) }

    it "uses the wedding time zone" do
      event = build(:event, wedding: build(:wedding, time_zone: "Asia/Kolkata"), starts_at: instant)
      expect(event.local_starts_on).to eq(Date.new(2027, 2, 9))
      ny = build(:event, wedding: build(:wedding, time_zone: "America/New_York"), starts_at: instant)
      expect(ny.local_starts_on).to eq(Date.new(2027, 2, 9))
      expect(ny.starts_at.in_time_zone("America/New_York").strftime("%H:%M")).to eq("12:30")
    end

    it "does not use the IST date for a late-night event in another zone" do
      late = Time.utc(2027, 2, 9, 23, 0)
      ny = build(:event, wedding: build(:wedding, time_zone: "America/New_York"), starts_at: late)
      expect(ny.local_starts_on).to eq(Date.new(2027, 2, 9))
      kolkata = build(:event, wedding: build(:wedding, time_zone: "Asia/Kolkata"), starts_at: late)
      expect(kolkata.local_starts_on).to eq(Date.new(2027, 2, 10))
    end
  end
end

RSpec.describe Event, "reminder lead time" do
  it "defaults to 30 minutes and rejects a negative value" do
    expect(create(:event).remind_minutes_before).to eq(30)
    expect(build(:event, remind_minutes_before: -1)).not_to be_valid
    expect(build(:event, remind_minutes_before: 0)).to be_valid
  end

  describe "address" do
    let(:record) { create(:event, address: "Old Fort, Jaipur", place_id: "old") }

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

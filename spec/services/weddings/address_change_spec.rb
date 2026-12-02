require "rails_helper"

RSpec.describe Weddings::AddressChange do
  include ActiveJob::TestHelper

  let(:user) { create(:user) }
  let(:wedding) { create(:wedding, address: "Old Fort, Jaipur", place_id: "old") }
  let(:future) { Time.zone.local(2026, 12, 20, 10) }

  around { |example| travel_to(Time.zone.local(2026, 12, 2)) { example.run } }

  before { stub_const("VenueChangeNoticeJob", Class.new(ApplicationJob) { def perform(*) = nil }) }

  def change_to(address, **attrs)
    wedding.assign_attributes(address: address, **attrs)
    described_class.new(wedding)
  end

  describe "#matching_events" do
    it "matches future events at the old address after squishing, hidden ones included" do
      a = create(:event, wedding: wedding, starts_at: future, address: "Old Fort, Jaipur")
      b = create(:event, wedding: wedding, starts_at: future, address: " Old  Fort, Jaipur ")
      c = create(:event, wedding: wedding, starts_at: future, address: "Old Fort, Jaipur", visible_to_guests: false)
      create(:event, wedding: wedding, starts_at: future, address: "Hotel Clarks")
      create(:event, wedding: wedding, starts_at: Time.zone.local(2026, 11, 1), address: "Old Fort, Jaipur")
      expect(change_to("New Palace, Jaipur").matching_events).to contain_exactly(a, b, c)
    end

    it "is empty when only other fields changed" do
      create(:event, wedding: wedding, starts_at: future, address: "Old Fort, Jaipur")
      wedding.assign_attributes(title: "Other")
      expect(described_class.new(wedding).matching_events).to be_empty
    end

    it "is empty when the address only differs in whitespace" do
      create(:event, wedding: wedding, starts_at: future, address: "Old Fort, Jaipur")
      expect(change_to("Old  Fort, Jaipur ").matching_events).to be_empty
    end

    it "matches addresses stored with a trailing CRLF or a non-breaking space" do
      crlf = create(:event, wedding: wedding, starts_at: future)
      crlf.update_column(:address, "Old Fort, Jaipur\r\n")
      nbsp = create(:event, wedding: wedding, starts_at: future)
      nbsp.update_column(:address, "Old\u00A0Fort, Jaipur")
      expect(change_to("New Palace, Jaipur").matching_events).to contain_exactly(crlf, nbsp)
    end

    [ nil, "" ].each do |old|
      it "is empty when the old address is #{old.inspect}" do
        wedding.update_columns(address: old)
        create(:event, wedding: wedding, starts_at: future, address: old)
        expect(change_to("New Palace").matching_events).to be_empty
      end
    end
  end

  describe "#apply!" do
    it "saves the wedding and moves matching events, clearing venue names" do
      match = create(:event, wedding: wedding, starts_at: future, address: "Old Fort, Jaipur", place_id: "old", venue_name: "Durbar Hall")
      other = create(:event, wedding: wedding, starts_at: future, address: "Hotel Clarks", venue_name: "Lawn")
      change = change_to("New Palace, Jaipur", place_id: "new")

      expect(change.apply!(user)).to eq([ match ])
      expect(wedding.reload).to have_attributes(address: "New Palace, Jaipur", place_id: "new")
      expect(match.reload).to have_attributes(address: "New Palace, Jaipur", place_id: "new", venue_name: nil)
      expect(other.reload).to have_attributes(address: "Hotel Clarks", venue_name: "Lawn")
    end

    it "enqueues the notice after commit when an updated event is visible" do
      a = create(:event, wedding: wedding, starts_at: future, address: "Old Fort, Jaipur")
      b = create(:event, wedding: wedding, starts_at: future, address: "Old Fort, Jaipur", visible_to_guests: false)
      expect { change_to("New Palace").apply!(user) }
        .to have_enqueued_job(VenueChangeNoticeJob).with(wedding.id, [ a.id, b.id ], user.id, "New Palace")
    end

    it "does not enqueue when every updated event is hidden" do
      create(:event, wedding: wedding, starts_at: future, address: "Old Fort, Jaipur", visible_to_guests: false)
      expect { change_to("New Palace").apply!(user) }.not_to have_enqueued_job(VenueChangeNoticeJob)
    end

    it "copies the wedding's place id, clearing the event's when the wedding has none" do
      event = create(:event, wedding: wedding, starts_at: future, address: "Old Fort, Jaipur", place_id: "old")
      change_to("New Palace", place_id: nil).apply!(user)
      expect(event.reload.place_id).to be_nil
    end

    it "only saves the wedding when the stored address changed since the form was built" do
      event = create(:event, wedding: wedding, starts_at: future, address: "Old Fort, Jaipur")
      change = change_to("New Palace")
      Wedding.where(id: wedding.id).update_all(address: "Somewhere Else")
      expect { change.apply!(user) }.not_to have_enqueued_job(VenueChangeNoticeJob)
      expect(wedding.reload.address).to eq("New Palace")
      expect(event.reload.address).to eq("Old Fort, Jaipur")
    end

    it "raises and changes nothing when the wedding is invalid" do
      event = create(:event, wedding: wedding, starts_at: future, address: "Old Fort, Jaipur")
      change = change_to("New Palace", title: "")
      expect { change.apply!(user) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(event.reload.address).to eq("Old Fort, Jaipur")
    end
  end
end

require "rails_helper"

RSpec.describe Households::SubmitResponse do
  let(:wedding) { create(:wedding) }
  let(:household) { create(:household, wedding:) }
  let!(:asha) { create(:guest, household:, name: "Asha") }
  let(:user) { create(:user, name: "Priya Organizer") }
  let(:travel) { { "arrival_on" => "2027-02-10", "transport_mode" => "train" } }

  def submit(params = {}, source: :guest, actor: :guest_link, enforce_deadline: true, **rest)
    described_class.call(household:, params: params.merge(rest).deep_stringify_keys, source:, actor:, enforce_deadline:)
  end

  def change_kinds = household.rsvp_changes.order(:id).pluck(:kind)

  describe "the family response" do
    it "records attending with a family arrival, the note and the WhatsApp choice" do
      result = submit(response: "attending", dietary_note: " No peanuts ", whatsapp_reminders: "0", travel:)

      expect(result).to be_ok
      expect(household.reload).to have_attributes(response: "attending", dietary_note: "No peanuts", whatsapp_reminders: false)
      expect(household.responded_at).to be_within(5.seconds).of(Time.current)
      expect(household.family_travel_plan).to have_attributes(arrival_on: Date.new(2027, 2, 10), transport_mode: "train")
      expect(household.rsvp_changes.find_by!(kind: "response")).to have_attributes(old_value: "pending", new_value: "attending", actor_label: "guest link")
    end

    it "requires an arrival date when attending and saves nothing otherwise" do
      result = submit(response: "attending", dietary_note: "Jain", members: [ { name: "Meera" } ])

      expect(result).not_to be_ok
      expect(result.errors).not_to be_empty
      expect(household.reload.response).to eq("pending")
      expect(household.dietary_note).to be_nil
      expect(household.guests.pluck(:name)).to eq([ "Asha" ])
      expect(household.rsvp_changes).to be_empty
    end

    it "does not require travel when declining" do
      expect(submit(response: "declined")).to be_ok
      expect(household.reload.response).to eq("declined")
    end

    it "asks a guest who has not answered to choose" do
      result = submit(dietary_note: "x")
      expect(result).not_to be_ok
      expect(household.reload.dietary_note).to be_nil
    end

    it "lets an organizer save a pending household without choosing" do
      result = submit({ dietary_note: "Jain" }, source: :organizer, actor: user, enforce_deadline: false)
      expect(result).to be_ok
      expect(household.reload).to have_attributes(response: "pending", dietary_note: "Jain", responded_at: nil)
    end

    it "does not log or restamp an unchanged response" do
      submit(response: "attending", travel:)
      stamped = household.reload.responded_at
      travel_to(1.hour.from_now) { submit(response: "attending", travel:) }

      expect(household.reload.responded_at).to eq(stamped)
      expect(change_kinds.count("response")).to eq(1)
    end

    it "rejects a dietary note over 500 characters" do
      result = submit(response: "declined", dietary_note: "x" * 501)
      expect(result).not_to be_ok
      expect(household.reload.response).to eq("pending")
    end

    it "ignores an unknown response value" do
      result = submit(response: "maybe")
      expect(result).not_to be_ok
    end
  end

  describe "the deadline" do
    before { wedding.update!(rsvp_deadline_on: Date.yesterday) }

    it "changes nothing for a guest" do
      result = submit(response: "attending", travel:, members: [ { name: "Meera" } ])

      expect(result).to be_closed
      expect(result).not_to be_ok
      expect(household.reload.response).to eq("pending")
      expect(household.guests.count).to eq(1)
      expect(household.rsvp_changes).to be_empty
    end

    it "does not lock out an organizer" do
      result = submit({ response: "attending", travel: }, source: :organizer, actor: user, enforce_deadline: false)
      expect(result).to be_ok
      expect(household.reload.response).to eq("attending")
      expect(household.rsvp_changes.first.actor_label).to eq("Priya Organizer")
    end
  end

  describe "members" do
    it "adds members as guest-added and unreviewed, never the main contact" do
      result = submit(response: "attending", travel:,
                      members: [ { name: " Meera Shah ", age_group: "child", relation: "Cousin", phone: "9876543210" } ])

      expect(result).to be_ok
      meera = household.guests.find_by!(name: "Meera Shah")
      expect(meera).to have_attributes(age_group: "child", relation: "Cousin", phone: nil,
                                       added_by_guest: true, reviewed_at: nil, main_contact: false)
      expect(asha.reload.main_contact).to be(true)
      change = household.rsvp_changes.find_by!(kind: "member_added")
      expect(change.new_value).to eq("Meera Shah")
    end

    it "adds organizer members as reviewed and organizer-added" do
      submit({ response: "attending", travel:, members: [ { name: "Meera" } ] }, source: :organizer, actor: user, enforce_deadline: false)

      expect(household.guests.find_by!(name: "Meera")).to have_attributes(added_by_guest: false, reviewed_at: be_present)
    end

    it "makes the first created member the main contact when the household has none" do
      empty = create(:household, wedding:)
      described_class.call(household: empty, params: { "response" => "attending", "travel" => travel, "members" => [ { "name" => "Kabir" }, { "name" => "Zoya" } ] },
                           source: :guest, actor: :guest_link)

      expect(empty.guests.find_by!(name: "Kabir").main_contact).to be(true)
      expect(empty.guests.find_by!(name: "Zoya").main_contact).to be(false)
    end

    it "does not duplicate same-name members (case, spaces)" do
      submit(response: "attending", travel:, members: [ { name: "Meera Shah" } ])
      submit(response: "attending", travel:, members: [ { name: "meera   shah" }, { name: "ASHA" } ])

      expect(household.guests.count).to eq(2)
      expect(change_kinds.count("member_added")).to eq(1)
    end

    it "skips blank add rows" do
      expect(submit(response: "attending", travel:, members: [ { name: "  " } ])).to be_ok
      expect(household.guests.count).to eq(1)
    end

    it "updates an existing member's details" do
      submit(response: "attending", travel:, members: [ { id: asha.id, name: "Asha Sharma", age_group: "adult", relation: "Mother" } ])
      expect(asha.reload).to have_attributes(name: "Asha Sharma", relation: "Mother")
    end

    it "ignores member ids from another household" do
      stranger = create(:guest, household: create(:household, wedding:), name: "Stranger")
      submit(response: "attending", travel:, members: [ { id: stranger.id, name: "Hacked", _destroy: "1" } ])

      expect(stranger.reload.name).to eq("Stranger")
      expect(Guest.where(name: "Hacked")).to be_empty
    end

    it "lets an organizer set a member's phone" do
      submit({ response: "attending", travel:, members: [ { name: "Meera", phone: "9811111222" } ] }, source: :organizer, actor: user)
      expect(household.guests.find_by!(name: "Meera").phone).to eq("+919811111222")
    end

    it "ignores a phone from a guest on new and existing members" do
      submit(response: "attending", travel:, members: [ { id: asha.id, name: "Asha", phone: "9811111222" } ])
      expect(asha.reload.phone).to be_nil
    end

    it "rejects an invalid phone from an organizer and saves nothing" do
      result = submit({ response: "attending", travel:, members: [ { name: "Meera", phone: "abc" } ] }, source: :organizer, actor: user)
      expect(result).not_to be_ok
      expect(household.reload.response).to eq("pending")
      expect(household.guests.count).to eq(1)
    end

    describe "removal" do
      let!(:added) { create(:guest, household:, name: "Meera", added_by_guest: true) }
      let!(:by_organizer) { create(:guest, household:, name: "Ravi", added_by_guest: false) }

      it "lets a guest remove a member they added and logs it" do
        submit(response: "attending", travel:, members: [ { id: added.id, name: "Meera", _destroy: "1" } ])

        expect(Guest.exists?(added.id)).to be(false)
        expect(household.rsvp_changes.find_by!(kind: "member_removed").old_value).to eq("Meera")
      end

      it "refuses a guest removing a member who holds a login number" do
        added.update!(phone: "+919811111222")
        result = submit(response: "attending", travel:, members: [ { id: added.id, name: "Meera", _destroy: "1" } ])

        expect(result.ok).to be(false)
        expect(result.errors).to include(I18n.t("households.submit_response.errors.remove_number_first", name: "Meera"))
        expect(Guest.find(added.id).phone).to eq("+919811111222")
        expect(change_kinds).not_to include("member_removed")
      end

      it "refuses it on a declined submit too" do
        added.update!(phone: "+919811111222")
        submit(response: "declined", members: [ { id: added.id, name: "Meera", _destroy: "1" } ])

        expect(Guest.exists?(added.id)).to be(true)
      end

      it "lets an organizer remove a member who holds a number" do
        added.update!(phone: "+919811111222")
        submit({ response: "attending", travel:, members: [ { id: added.id, _destroy: "1" } ] },
               source: :organizer, actor: user, enforce_deadline: false)

        expect(Guest.exists?(added.id)).to be(false)
      end

      it "keeps organizer-added members and the main contact despite a crafted _destroy" do
        submit(response: "attending", travel:,
               members: [ { id: by_organizer.id, name: "Ravi", _destroy: "1" }, { id: asha.id, name: "Asha", _destroy: "1" } ])

        expect(Guest.exists?(by_organizer.id)).to be(true)
        expect(Guest.exists?(asha.id)).to be(true)
        expect(change_kinds).not_to include("member_removed")
      end

      it "lets an organizer remove anyone except the main contact" do
        submit({ response: "attending", travel:, members: [ { id: by_organizer.id, _destroy: "1" }, { id: asha.id, _destroy: "1" } ] },
               source: :organizer, actor: user, enforce_deadline: false)

        expect(Guest.exists?(by_organizer.id)).to be(false)
        expect(Guest.exists?(asha.id)).to be(true)
      end

      it "lets an organizer move the main contact and then remove the old one" do
        submit({ response: "attending", travel:, main_contact_id: by_organizer.id, members: [ { id: asha.id, _destroy: "1" } ] },
               source: :organizer, actor: user, enforce_deadline: false)

        expect(Guest.exists?(asha.id)).to be(false)
        expect(by_organizer.reload.main_contact).to be(true)
        expect(household.guests.where(main_contact: true).count).to eq(1)
      end

      it "ignores main_contact_id from a guest and foreign ids from an organizer" do
        stranger = create(:guest, household: create(:household, wedding:))
        submit(response: "attending", travel:, main_contact_id: by_organizer.id)
        submit({ response: "attending", travel:, main_contact_id: stranger.id }, source: :organizer, actor: user, enforce_deadline: false)

        expect(asha.reload.main_contact).to be(true)
        expect(stranger.reload.main_contact).to be(true) # its own household's contact, untouched
        expect(by_organizer.reload.main_contact).to be(false)
      end
    end

    it "ignores a guest-supplied added_by_guest, reviewed_at and main_contact" do
      submit(response: "attending", travel:,
             members: [ { name: "Meera", added_by_guest: "0", reviewed_at: Time.current.iso8601, main_contact: "1" } ])

      expect(household.guests.find_by!(name: "Meera")).to have_attributes(added_by_guest: true, reviewed_at: nil, main_contact: false)
    end
  end

  describe "keeping data when the answer changes" do
    it "keeps members and travel through attending, declined, attending" do
      submit(response: "attending", travel:, members: [ { name: "Meera", travels_separately: "1", travel: { arrival_on: "2027-02-09" } } ])
      submit(response: "declined")
      submit(response: "attending", travel:)

      expect(household.reload.response).to eq("attending")
      expect(household.guests.pluck(:name)).to contain_exactly("Asha", "Meera")
      expect(household.family_travel_plan.arrival_on).to eq(Date.new(2027, 2, 10))
      expect(household.guests.find_by!(name: "Meera").travel_plan.arrival_on).to eq(Date.new(2027, 2, 9))
      expect(change_kinds.count("response")).to eq(3)
    end

    it "keeps the family plan when declining with blank travel fields" do
      submit(response: "attending", travel:)
      submit(response: "declined", travel: { arrival_on: "", transport_mode: "" })

      expect(household.family_travel_plan.arrival_on).to eq(Date.new(2027, 2, 10))
    end
  end

  describe "travel" do
    it "stores the family plan fields and updates in place" do
      submit(response: "attending", travel: travel.merge("arrival_time" => "14:30", "departure_on" => "2027-02-15", "transport_number" => "12951",
                                                      "station" => "Mumbai Central", "needs_parking" => "1"))
      submit(response: "attending", travel: travel.merge("station" => "Surat", "departure_on" => "", "needs_parking" => "0"))

      plan = household.reload.family_travel_plan
      expect(TravelPlan.where(household:, guest_id: nil).count).to eq(1)
      expect(plan).to have_attributes(station: "Surat", needs_parking: false, departure_on: nil)
    end

    it "rejects a departure before the arrival" do
      result = submit(response: "attending", travel: travel.merge("departure_on" => "2027-02-09"))
      expect(result).not_to be_ok
      expect(household.reload.family_travel_plan).to be_nil
    end

    it "logs travel_changed once per submit when any plan changed" do
      submit(response: "attending", travel:,
             members: [ { name: "Meera", travels_separately: "1", travel: { arrival_on: "2027-02-09" } },
                        { name: "Kabir", travels_separately: "1", travel: { arrival_on: "2027-02-11" } } ])

      expect(change_kinds.count("travel_changed")).to eq(1)

      submit(response: "attending", travel:)
      expect(change_kinds.count("travel_changed")).to eq(1)
    end

    it "gives a member their own plan and removes it when unticked" do
      submit(response: "attending", travel:, members: [ { name: "Meera", travels_separately: "1", travel: { arrival_on: "2027-02-09", station: "Pune" } } ])
      meera = household.guests.find_by!(name: "Meera")
      expect(meera.travel_plan).to have_attributes(station: "Pune", household_id: household.id)

      submit(response: "attending", travel:, members: [ { id: meera.id, name: "Meera", travels_separately: "0", travel: { arrival_on: "2027-02-09" } } ])
      expect(meera.reload.travel_plan).to be_nil
      expect(household.family_travel_plan).to be_present
      expect(change_kinds.count("travel_changed")).to eq(2)
    end

    it "leaves a member's plan alone when the flag is not submitted" do
      meera = create(:guest, household:, name: "Meera", added_by_guest: true)
      create(:travel_plan, household:, guest: meera)
      submit(response: "attending", travel:, members: [ { id: meera.id, name: "Meera" } ])

      expect(meera.reload.travel_plan).to be_present
    end
  end

  it "rolls everything back when one member is invalid" do
    result = submit(response: "attending", travel:, members: [ { name: "Meera" }, { name: "Kabir", age_group: "adult", relation: "x" * 51 } ])

    expect(result).not_to be_ok
    expect(household.guests.pluck(:name)).to eq([ "Asha" ])
    expect(household.rsvp_changes).to be_empty
  end

  describe "robustness fixes" do
    it "treats a blank needs_parking as false for the family and for a member" do
      result = submit(response: "attending", travel: travel.merge("needs_parking" => ""),
                      members: [ { id: asha.id, travels_separately: "1", travel: { arrival_on: "2027-02-11", needs_parking: "" } } ])

      expect(result).to be_ok
      expect(household.reload.family_travel_plan.needs_parking).to be(false)
      expect(asha.reload.travel_plan.needs_parking).to be(false)
    end

    it "lets a rename free the old name for a new member" do
      result = submit({ response: "attending", travel:, members: [ { id: asha.id, name: "Mira" }, { name: "Asha" } ] })

      expect(result).to be_ok
      expect(household.guests.order(:id).pluck(:name)).to eq(%w[Mira Asha])
    end

    it "applies member edits and removals when declining, keeping members and travel" do
      extra = create(:guest, household:, name: "Extra", added_by_guest: true)
      create(:travel_plan, household:, guest: nil)
      result = submit({ response: "declined", members: [ { id: asha.id, name: "Asha Rao", relation: "Aunt" }, { id: extra.id, _destroy: "1" }, { name: "New one" } ] },
                      source: :organizer, actor: user, enforce_deadline: false)

      expect(result).to be_ok
      expect(household.guests.pluck(:name, :relation)).to eq([ [ "Asha Rao", "Aunt" ] ])
      expect(household.reload.family_travel_plan).to be_present
      expect(household.response).to eq("declined")
    end
  end
end

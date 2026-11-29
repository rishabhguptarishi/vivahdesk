require "rails_helper"

RSpec.describe Guests::SubmitRsvp do
  let(:wedding) { create(:wedding) }
  let(:household) { create(:household, wedding:, seats_allowed: 3) }
  let!(:sangeet) { create(:event, wedding:, name: "Sangeet") }
  let!(:wedding_event) { create(:event, wedding:, name: "Wedding") }
  let!(:hidden) { create(:event, wedding:, name: "Hidden", visible_to_guests: false) }
  let!(:uninvited) { create(:event, wedding:, name: "Uninvited") }
  let!(:asha) { create(:guest, household:, name: "Asha") }
  let!(:ravi) { create(:guest, household:, name: "Ravi") }

  before do
    [ sangeet, wedding_event, hidden ].each { |event| create(:event_invitation, household:, event:) }
  end

  def submit(answers: {}, new_guests: [], **opts)
    described_class.call(household:, answers:, new_guests:, **opts)
  end

  def status(guest, event) = Rsvp.find_by!(guest:, event:).status

  it "records answers per guest and event through Rsvps::Record" do
    result = submit(answers: { asha.id.to_s => { "events" => { sangeet.id.to_s => "attending", wedding_event.id.to_s => "declined" } } })

    expect(result.ok).to be(true)
    expect(result.errors).to eq([])
    expect(status(asha, sangeet)).to eq("attending")
    expect(status(asha, wedding_event)).to eq("declined")
    expect(Rsvp.find_by!(guest: asha, event: sangeet)).to have_attributes(source: "guest", last_changed_by: "guest link")
    expect(status(ravi, sangeet)).to eq("pending")
  end

  it "accepts integer keys and leaves blank or unknown statuses unchanged" do
    submit(answers: { asha.id => { "events" => { sangeet.id => "attending" } } })
    submit(answers: { asha.id => { "events" => { sangeet.id => "", wedding_event.id => "maybe" } } })

    expect(status(asha, sangeet)).to eq("attending")
    expect(status(asha, wedding_event)).to eq("pending")
  end

  it "ignores events that are hidden or not invited, and guests of other households" do
    stranger = create(:guest)
    result = submit(answers: {
      asha.id.to_s => { "events" => { hidden.id.to_s => "attending", uninvited.id.to_s => "attending" } },
      stranger.id.to_s => { "events" => { sangeet.id.to_s => "attending" } }
    })

    expect(result.ok).to be(true)
    expect(status(asha, hidden)).to eq("pending")
    expect(Rsvp.where(guest: asha, event: uninvited)).to be_empty
    expect(Rsvp.where(guest: stranger, status: "attending")).to be_empty
    expect(RsvpChange.count).to eq(0)
  end

  it "updates meal and dietary notes with validated values" do
    submit(answers: { asha.id.to_s => { "meal_preference" => "jain", "dietary_notes" => "  no peanuts " },
                      ravi.id.to_s => { "meal_preference" => "bogus" } })

    expect(asha.reload).to have_attributes(meal_preference: "jain", dietary_notes: "no peanuts")
    expect(ravi.reload.meal_preference).to be_nil
  end

  it "adds plus-ones up to the open seats, drops the rest and reports it" do
    result = submit(new_guests: [
      { "name" => "Meera", "age_group" => "child", "meal_preference" => "veg", "events" => { sangeet.id.to_s => "attending" } },
      { "name" => "Kabir", "events" => {} }
    ])

    expect(household.guests.count).to eq(3)
    expect(household.guests.pluck(:name)).to contain_exactly("Asha", "Ravi", "Meera")
    expect(result.ok).to be(true)
    expect(result.errors.join).to match(/seat limit/i)
    meera = household.guests.find_by!(name: "Meera")
    expect(meera).to have_attributes(age_group: "child", meal_preference: "veg")
    expect(status(meera, sangeet)).to eq("attending")
    expect(status(meera, wedding_event)).to eq("pending")
  end

  it "skips blank names and falls back to adult for an unknown age group" do
    submit(new_guests: [ { "name" => "  " }, { "name" => "Meera", "age_group" => "alien" } ])

    expect(household.guests.pluck(:name)).to contain_exactly("Asha", "Ravi", "Meera")
    expect(household.guests.find_by!(name: "Meera").age_group).to eq("adult")
  end

  it "is idempotent: the same payload twice creates no duplicate and one change per real change" do
    payload = { answers: { asha.id.to_s => { "events" => { sangeet.id.to_s => "attending" } } },
                new_guests: [ { "name" => "Meera", "events" => { sangeet.id.to_s => "declined" } } ] }

    submit(**payload)
    expect { submit(**payload) }.not_to change { [ Guest.count, RsvpChange.count ] }
    expect(RsvpChange.where(kind: "rsvp").count).to eq(2)
  end

  it "treats a plus-one whose name matches an existing guest as that guest, case-insensitively" do
    result = submit(new_guests: [ { "name" => " ASHA ", "events" => { sangeet.id.to_s => "declined" } } ])

    expect(household.guests.count).to eq(2)
    expect(status(asha, sangeet)).to eq("declined")
    expect(result.errors).to eq([])
  end

  it "does not create the same new name twice within one submit" do
    submit(new_guests: [ { "name" => "Meera" }, { "name" => "meera" } ])

    expect(household.guests.where("lower(name) = 'meera'").count).to eq(1)
  end

  context "when the deadline has passed" do
    before { wedding.update!(rsvp_deadline_on: Date.yesterday) }

    it "changes nothing and reports closed" do
      result = submit(answers: { asha.id.to_s => { "events" => { sangeet.id.to_s => "attending" } } },
                      new_guests: [ { "name" => "Meera" } ])

      expect(result).to have_attributes(ok: false, closed: true)
      expect(status(asha, sangeet)).to eq("pending")
      expect(household.guests.count).to eq(2)
    end

    it "still applies when the deadline is not enforced (organizer path)" do
      result = submit(answers: { asha.id.to_s => { "events" => { sangeet.id.to_s => "attending" } } }, enforce_deadline: false)

      expect(result.ok).to be(true)
      expect(status(asha, sangeet)).to eq("attending")
    end
  end

  it "rolls back everything when recording fails midway" do
    allow(Rsvps::Record).to receive(:call).and_raise(ActiveRecord::StatementInvalid)

    expect do
      submit(answers: { asha.id.to_s => { "events" => { sangeet.id.to_s => "attending" } } },
             new_guests: [ { "name" => "Meera" } ])
    end.to raise_error(ActiveRecord::StatementInvalid)
    expect(household.guests.count).to eq(2)
  end

  it "lets organizers answer hidden events too, but never uninvited ones" do
    user = create(:user)
    result = submit(source: :organizer, actor: user, enforce_deadline: false,
                    answers: { asha.id.to_s => { "events" => { hidden.id.to_s => "attending", uninvited.id.to_s => "attending" } } })

    expect(result.ok).to be(true)
    expect(status(asha, hidden)).to eq("attending")
    expect(Rsvp.find_by!(guest: asha, event: hidden)).to have_attributes(source: "organizer")
    expect(Rsvp.where(guest: asha, event: uninvited)).to be_empty
  end

  it "does not blank an existing guest's meal or notes from a plus-one row with the same name" do
    asha.update!(meal_preference: "veg", dietary_notes: "No nuts")
    submit(new_guests: [ { "name" => "asha", "meal_preference" => "", "dietary_notes" => "", "events" => { sangeet.id.to_s => "attending" } } ])

    expect(asha.reload).to have_attributes(meal_preference: "veg", dietary_notes: "No nuts")
    expect(status(asha, sangeet)).to eq("attending")
  end

  it "applies non-blank values from a same-name plus-one row to the existing guest" do
    submit(new_guests: [ { "name" => "Asha", "meal_preference" => "jain", "dietary_notes" => "Gluten free" } ])

    expect(asha.reload).to have_attributes(meal_preference: "jain", dietary_notes: "Gluten free")
  end
end

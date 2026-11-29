require "rails_helper"

RSpec.describe "Organizer RSVP entry", type: :system do
  let(:user) { create(:user, name: "Priya Organizer") }
  let(:wedding) { create(:wedding, rsvp_deadline_on: Date.new(2020, 1, 1)) }
  let(:household) { create(:household, wedding:, name: "Sharma family") }
  let!(:mehendi) { create(:event, wedding:, name: "Mehendi") }
  let!(:private_puja) { create(:event, wedding:, name: "Private puja", visible_to_guests: false) }
  let!(:asha) { create(:guest, household:, name: "Asha") }

  before do
    create(:membership, user:, wedding:)
    create(:event_invitation, household:, event: mehendi)
    create(:event_invitation, household:, event: private_puja)
    sign_in(user)
  end

  it "records answers after the deadline, including hidden events, with the organizer as source" do
    visit edit_wedding_household_rsvp_path(wedding, household)
    choose "answers_#{asha.id}_events_#{mehendi.id}_attending"
    choose "answers_#{asha.id}_events_#{private_puja.id}_declined"
    click_button "Save answers"

    expect(page).to have_content("Answers saved")
    expect(Rsvp.find_by!(guest: asha, event: mehendi)).to have_attributes(status: "attending", source: "organizer", last_changed_by: "Priya Organizer")
    expect(Rsvp.find_by!(guest: asha, event: private_puja).status).to eq("declined")
  end

  it "keeps hidden events off the guest page" do
    visit edit_wedding_household_rsvp_path(wedding, household)
    choose "answers_#{asha.id}_events_#{private_puja.id}_attending"
    click_button "Save answers"

    visit guest_rsvp_path(token: household.token)
    expect(page).to have_content("Mehendi")
    expect(page).to have_no_content("Private puja")
  end

  it "lists changes newest first with who made them" do
    Rsvps::Record.call(guest: asha, event: mehendi, status: "attending", source: :guest, actor: :guest_link)
    travel_to(1.hour.from_now) do
      Rsvps::Record.call(guest: asha, event: mehendi, status: "declined", source: :organizer, actor: user)
    end
    travel_to(2.hours.from_now) do
      RsvpChange.create!(wedding:, household:, kind: "token_regenerated", actor_label: "Priya Organizer")
    end

    visit edit_wedding_household_rsvp_path(wedding, household)
    items = all("#rsvp-history li").map(&:text)

    expect(items.size).to eq(3)
    expect(items[0]).to include("Link regenerated")
    expect(items[1]).to include("Priya Organizer", "Asha", "Mehendi", "Attending", "Declined")
    expect(items[2]).to include("guest link", "Asha", "Mehendi", "Pending", "Attending")
  end

  it "adds a Record answers link to each household row" do
    visit wedding_households_path(wedding)
    click_link "Record answers"

    expect(page).to have_current_path(edit_wedding_household_rsvp_path(wedding, household))
  end
end

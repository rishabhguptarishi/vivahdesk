require "rails_helper"

RSpec.describe "Organizer RSVP entry", type: :system do
  let(:user) { create(:user, name: "Priya Organizer") }
  let(:wedding) { create(:wedding, rsvp_deadline_on: Date.new(2020, 1, 1)) }
  let(:household) { create(:household, wedding:, name: "Sharma family") }
  let!(:asha) { create(:guest, household:, name: "Asha") }

  before do
    create(:membership, user:, wedding:)
    sign_in(user)
  end

  it "records a phone-call answer after the deadline with the organizer as the actor" do
    visit edit_wedding_household_rsvp_path(wedding, household)
    choose "Yes, we are coming"
    fill_in "travel_arrival_on", with: "2027-02-10"
    fill_in "members_1_name", with: "Meera"
    click_button "Save answers"

    expect(page).to have_content("Answers saved")
    expect(household.reload.response).to eq("attending")
    expect(household.guests.find_by!(name: "Meera").added_by_guest).to be(false)
    expect(page).to have_css("#rsvp-history li", text: "Priya Organizer")
  end

  it "lists changes newest first with who made them" do
    travel_to(1.hour.ago) do
      Households::SubmitResponse.call(household:, params: { "response" => "declined" }, source: :guest, actor: :guest_link, enforce_deadline: false)
    end
    travel_to(1.hour.from_now) do
      Households::SubmitResponse.call(household:, params: { "response" => "attending", "travel" => { "arrival_on" => "2027-02-10" } },
                                      source: :organizer, actor: user, enforce_deadline: false)
    end
    RsvpChange.create!(wedding:, household:, kind: "token_regenerated", actor_label: "Priya Organizer", created_at: 3.hours.from_now)

    visit edit_wedding_household_rsvp_path(wedding, household)
    items = all("#rsvp-history li").map(&:text)

    expect(items.first).to include("Link regenerated")
    expect(items.last).to include("guest link", "Pending to Declined")
    expect(items.join).to include("Priya Organizer", "Declined to Attending", "Travel plan changed")
  end

  it "adds a Record answers link to each household row" do
    visit wedding_households_path(wedding)
    click_link "Record answers"

    expect(page).to have_current_path(edit_wedding_household_rsvp_path(wedding, household))
  end
end

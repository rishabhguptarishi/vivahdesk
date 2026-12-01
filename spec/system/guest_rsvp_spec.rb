require "rails_helper"

RSpec.describe "Guest RSVP", type: :system do
  let(:wedding) { create(:wedding, title: "Asha & Ravi") }
  let(:household) { create(:household, wedding:, name: "Sharma family") }
  let!(:sangeet) { create(:event, wedding:, name: "Sangeet", starts_at: Time.utc(2027, 2, 11, 13, 0)) }
  let!(:asha) { create(:guest, household:, name: "Asha", phone: "+919876543210") }

  it "lets a family add people and a separate traveller on a phone-width screen", js: true do
    page.current_window.resize_to(375, 812)
    guest_sign_in(wedding, "9876543210")
    visit guest_rsvp_path(invite_token: wedding.invite_token)

    expect(page).to have_content("Asha & Ravi")
    choose "Yes, we are coming"
    fill_in "travel_arrival_on", with: Date.new(2027, 2, 10)
    fill_in "members_1_name", with: "Meera"
    click_button "Add another person"
    within(all("[data-member-row]").last) do
      fill_in "Name", with: "Kabir"
      check "Travelling separately"
      fill_in "Arrival date", with: Date.new(2027, 2, 9)
    end
    click_button "Save my answers"

    expect(page).to have_content("Thank you")
    expect(page).to have_content("Meera")
    expect(page).to have_content("Kabir")
    expect(household.guests.pluck(:name)).to contain_exactly("Asha", "Meera", "Kabir")
    expect(household.guests.find_by!(name: "Kabir").travel_plan.arrival_on).to eq(Date.new(2027, 2, 9))
    expect(household.guests.find_by!(name: "Meera").travel_plan).to be_nil
    expect(household.reload.family_travel_plan.arrival_on).to eq(Date.new(2027, 2, 10))
    expect(page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")).to be(true)
  end

  it "works without JavaScript and keeps saved answers" do
    guest_sign_in(wedding, "9876543210")
    visit guest_rsvp_path(invite_token: wedding.invite_token)
    choose "Yes, we are coming"
    fill_in "travel_arrival_on", with: "2027-02-10"
    fill_in "members_1_name", with: "Meera"
    click_button "Save my answers"

    expect(page).to have_content("Thank you")
    expect(page).to have_checked_field("response_attending")
    expect(page).to have_field("members_1_name", with: "Meera")
    expect(page).to have_field("travel_arrival_on", with: "2027-02-10")
  end
end

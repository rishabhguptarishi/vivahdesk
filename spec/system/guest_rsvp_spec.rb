require "rails_helper"

RSpec.describe "Guest RSVP", type: :system do
  let(:wedding) { create(:wedding, title: "Asha & Ravi") }
  let(:household) { create(:household, wedding:, name: "Sharma family", seats_allowed: 4) }
  let!(:mehendi) { create(:event, wedding:, name: "Mehendi") }
  let!(:sangeet) { create(:event, wedding:, name: "Sangeet", starts_at: Time.utc(2027, 2, 11, 13, 0)) }
  let!(:asha) { create(:guest, household:, name: "Asha") }
  let!(:ravi) { create(:guest, household:, name: "Ravi") }

  before do
    create(:event_invitation, household:, event: mehendi)
    create(:event_invitation, household:, event: sangeet)
  end

  def answer(guest, event, status)
    choose "answers_#{guest.id}_events_#{event.id}_#{status}"
  end

  it "lets a guest answer every event on a phone-width screen and see a confirmation", js: true do
    page.current_window.resize_to(375, 812)
    visit guest_rsvp_path(token: household.token)

    expect(page).to have_content("Asha & Ravi")
    answer(asha, mehendi, "attending")
    answer(asha, sangeet, "attending")
    answer(ravi, mehendi, "declined")
    answer(ravi, sangeet, "attending")
    select "Vegetarian", from: "answers_#{asha.id}_meal_preference"
    fill_in "new_guests_0_name", with: "Meera"
    choose "new_guests_0_events_#{sangeet.id}_attending"
    click_button "Save my answers"

    expect(page).to have_content("Thank you")
    expect(page).to have_content("Meera")
    expect(Rsvp.where(status: "attending").count).to eq(4)
    expect(Rsvp.find_by!(guest: ravi, event: mehendi).status).to eq("declined")
    expect(page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")).to be(true)
  end

  it "works without JavaScript and preselects saved answers" do
    visit guest_rsvp_path(token: household.token)
    answer(asha, mehendi, "attending")
    click_button "Save my answers"

    expect(page).to have_content("Thank you")
    expect(page).to have_checked_field("answers_#{asha.id}_events_#{mehendi.id}_attending")
  end
end

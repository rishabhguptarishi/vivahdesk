require "rails_helper"

RSpec.describe "Wedding address change", type: :system, js: true do
  let(:user) { create(:user) }
  let(:wedding) { create(:wedding, address: "Old Fort, Jaipur", starts_on: Date.new(2027, 2, 12)) }

  before do
    stub_const("VenueChangeNoticeJob", Class.new(ApplicationJob) { def perform(*) = nil })
    create(:membership, user: user, wedding: wedding, role: "organizer")
    create(:event, wedding: wedding, name: "Mehendi", address: "Old Fort, Jaipur", starts_at: Time.utc(2027, 2, 11, 13))
  end

  it "confirms the new address in the browser and moves the events" do
    sign_in(user)
    visit edit_wedding_path(wedding)
    fill_in "Wedding address", with: "New Palace, Jaipur"
    click_button "Save settings"

    expect(page).to have_content("These events use the old address")
    click_button "Update the events too"

    expect(page).to have_current_path(wedding_events_path(wedding))
    expect(page).to have_content("Updated the address on Mehendi")
    expect(wedding.reload.address).to eq("New Palace, Jaipur")
  end
end

require "rails_helper"

RSpec.describe "Guest phone login", type: :system do
  let(:wedding) { create(:wedding, title: "Asha & Ravi") }
  let(:household) { create(:household, wedding:, name: "Sharma family") }
  let!(:sangeet) { create(:event, wedding:, name: "Sangeet", starts_at: Time.utc(2027, 2, 11, 13, 0)) }
  let!(:raj) { create(:guest, household:, name: "Raj Sharma", phone: "+919876543210", main_contact: true) }
  let!(:sita) { create(:guest, household:, name: "Sita Sharma") }

  def request_code_for(phone)
    fill_in "phone", with: phone
    find("input[type=submit]").click
    fill_in "code", with: Otp::LogSender.deliveries.last[:code]
    find("input[type=submit]").click
  end

  it "takes a guest from the invite link to their family page, an extra login number and back out" do
    visit guest_invite_path(invite_token: wedding.invite_token)
    click_on "Reply / update my family"
    request_code_for("98765 43210")

    expect(page).to have_current_path(guest_rsvp_path(invite_token: wedding.invite_token))
    expect(page).to have_content("Sharma family")

    choose "Yes, we are coming"
    fill_in "travel_arrival_on", with: "2027-02-10"
    click_button "Save my answers"
    expect(page).to have_content("Thank you, your answer is saved.")
    expect(page).to have_checked_field("response_attending")

    within("#login-numbers") do
      select "Sita Sharma", from: "Whose number is it?"
      fill_in "Mobile number", with: "91234 56789"
      click_button "Add number"
    end
    expect(page).to have_content("Added a login number for Sita Sharma.")
    expect(sita.reload.phone).to eq("+919123456789")

    click_button "Log out"
    expect(page).to have_current_path(guest_invite_path(invite_token: wedding.invite_token))
    expect(page).to have_content("Reply / update my family")
    visit guest_rsvp_path(invite_token: wedding.invite_token)
    expect(page).to have_no_content("Login numbers")
  end

  it "lets an unknown number ask to join a family, and logs in once an organizer approves it" do
    visit new_guest_login_path(invite_token: wedding.invite_token)
    request_code_for("93000 11122")
    expect(page).to have_content("Find your family")

    within("form[action$=\"/find\"]") { fill_in "Your name", with: "Raj Sharma" }
    click_button "Find my family"
    expect(page).to have_content("Sharma family")
    expect(page).to have_content("+91 98•••••210")
    expect(page).to have_no_content("9876543210")
    click_button "Ask to add my number to this family"
    expect(page).to have_content("Your request is waiting for the hosts")

    organizer = create(:user)
    create(:membership, user: organizer, wedding:)
    Capybara.reset_sessions!
    sign_in(organizer)
    visit wedding_guest_requests_path(wedding)
    expect(page).to have_content("Raj Sharma")
    within("li.card") do
      choose "Sita Sharma"
      click_button "Approve"
    end
    expect(page).to have_content("Approved")
    expect(sita.reload.phone).to eq("+919300011122")

    Capybara.reset_sessions!
    visit new_guest_login_path(invite_token: wedding.invite_token)
    request_code_for("93000 11122")
    expect(page).to have_current_path(guest_rsvp_path(invite_token: wedding.invite_token))
    expect(page).to have_content("Sharma family")
  end

  it "shows the Hindi login page with ?locale=hi" do
    visit new_guest_login_path(invite_token: wedding.invite_token, locale: "hi")
    expect(page).to have_css("h1", text: "लॉग इन करें")
    fill_in "phone", with: "98765 43210"
    find("input[type=submit]").click
    expect(page).to have_button("जाँचें")
    fill_in "code", with: Otp::LogSender.deliveries.last[:code]
    find("input[type=submit]").click
    expect(page).to have_current_path(/family/)
    expect(page).to have_content("लॉग इन नंबर")
  end
end

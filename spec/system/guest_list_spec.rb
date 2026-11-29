require "rails_helper"

RSpec.describe "Guest list", type: :system do
  let(:user) { create(:user) }
  let(:wedding) { create(:wedding) }

  before { create(:membership, user: user, wedding: wedding) }

  it "saves a household with a language and guests from the form" do
    sign_in(user)
    visit new_wedding_household_path(wedding)
    fill_in "Household name", with: "Gupta family"
    select "हिन्दी", from: "Language"
    select "Groom's side", from: "Side"
    fill_in "household_guests_attributes_0_name", with: "Anil Gupta"
    click_button "Save household"

    expect(page).to have_content("Gupta family")
    household = Household.find_by!(name: "Gupta family")
    expect(household.locale).to eq("hi")
    expect(household.guests.pluck(:name)).to eq([ "Anil Gupta" ])
    expect(household.guests.first).to have_attributes(main_contact: true, added_by_guest: false)
  end

  it "adds and removes guest rows without a page load", js: true do
    sign_in(user)
    visit new_wedding_household_path(wedding)
    fill_in "Household name", with: "Gupta family"
    fill_in "household_guests_attributes_0_name", with: "Anil"
    click_button "Add member"
    expect(page).to have_css("[data-guest-row]", count: 2)
    all("[data-guest-row]").last.find("input[type=text]", match: :first).set("Meena")
    first("[data-guest-row]").click_button("Remove")
    expect(page).to have_css("[data-guest-row]", count: 1)
    click_button "Save household"

    expect(page).to have_content("Meena")
    expect(Household.last.guests.pluck(:name)).to eq([ "Meena" ])
  end

  it "removes a saved guest from the edit form", js: true do
    household = create(:household, wedding: wedding, name: "Sharma family")
    create(:guest, household: household, name: "Raj")
    create(:guest, household: household, name: "Sita")

    sign_in(user)
    visit edit_wedding_household_path(wedding, household)
    row = all("[data-guest-row]").find { |r| r.find("input[id$=_name]").value == "Sita" }
    row.click_button "Remove"
    click_button "Save household"

    expect(page).to have_content("Sharma family")
    expect(household.guests.reload.pluck(:name)).to eq([ "Raj" ])
  end

  it "asks for confirmation, then deletes a household and its members", js: true do
    household = create(:household, wedding: wedding, name: "Sharma family")
    guest = create(:guest, household: household, name: "Raj")

    sign_in(user)
    visit wedding_households_path(wedding)
    expect(page).to have_content("Sharma family")
    accept_confirm { click_button "Delete" }

    expect(page).to have_no_content("Sharma family")
    expect(Household.exists?(household.id)).to be(false)
    expect(Guest.exists?(guest.id)).to be(false)
  end

  it "moves the main contact with the radio on the edit form", js: true do
    household = create(:household, wedding: wedding, name: "Sharma family")
    create(:guest, household: household, name: "Raj")
    sita = create(:guest, household: household, name: "Sita")

    sign_in(user)
    visit edit_wedding_household_path(wedding, household)
    all("input[type=radio][name=main_contact]").last.choose
    click_button "Save household"

    expect(page).to have_content("Sharma family")
    expect(sita.reload.main_contact).to be(true)
  end

  it "clears the New badge with Mark as reviewed", js: true do
    household = create(:household, wedding: wedding, name: "Sharma family", response: "attending")
    create(:guest, household: household, name: "Raj")
    added = create(:guest, household: household, name: "Meera", added_by_guest: true)

    sign_in(user)
    visit wedding_households_path(wedding)
    expect(page).to have_content("New")
    click_button "Mark as reviewed"

    expect(page).to have_no_button("Mark as reviewed")
    expect(added.reload.reviewed_at).to be_present
  end

  it "keeps the household when the confirmation is dismissed", js: true do
    household = create(:household, wedding: wedding, name: "Sharma family")
    sign_in(user)
    visit wedding_households_path(wedding)
    dismiss_confirm { click_button "Delete" }
    expect(page).to have_content("Sharma family")
    expect(Household.exists?(household.id)).to be(true)
  end
end

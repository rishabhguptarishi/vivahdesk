require "rails_helper"

RSpec.describe "Languages", type: :system do
  let(:wedding) { create(:wedding, title: "Asha & Ravi", rsvp_deadline_on: Date.new(2027, 2, 1)) }
  let(:household) { create(:household, wedding:, name: "शर्मा परिवार", locale: "hi") }
  let!(:event) { create(:event, wedding:, name: "Mehendi") }

  before do
    create(:event_invitation, household:, event:)
    @guest = create(:guest, household:, name: "आशा शर्मा")
  end

  describe "guest page" do
    it "shows Hindi by default for a Hindi household, with a working toggle to English and back" do
      visit guest_rsvp_path(token: household.token)

      expect(page).to have_css("html[lang=hi]")
      expect(page).to have_button("मेरे उत्तर सहेजें")
      expect(page).to have_content("शर्मा परिवार")

      click_link "English"
      expect(page).to have_css("html[lang=en]")
      expect(page).to have_button("Save my answers")
      expect(page).to have_current_path(guest_rsvp_path(token: household.token, locale: "en"))

      click_link "हिन्दी"
      expect(page).to have_css("html[lang=hi]")
      expect(page).to have_current_path(guest_rsvp_path(token: household.token, locale: "hi"))
    end

    it "defaults an English household to English and offers Hindi" do
      english = create(:household, wedding:, name: "Gupta family", locale: "en")
      visit guest_rsvp_path(token: english.token)

      expect(page).to have_css("html[lang=en]")
      click_link "हिन्दी"
      expect(page).to have_css("html[lang=hi]")
    end

    it "keeps a guest's toggled language when the answers are saved (hi household switched to English)" do
      visit guest_rsvp_path(token: household.token)
      click_link "English"
      choose "answers_#{@guest.id}_events_#{event.id}_attending"
      click_button "Save my answers"

      expect(page).to have_css("html[lang=en]")
      expect(page).to have_content("Thank you")
    end

    it "keeps a guest's toggled language when the answers are saved (en household viewed in Hindi)" do
      english = create(:household, wedding:, name: "Gupta family", locale: "en")
      create(:event_invitation, household: english, event:)
      guest = create(:guest, household: english, name: "Ravi")
      visit guest_rsvp_path(token: english.token, locale: "hi")
      choose "answers_#{guest.id}_events_#{event.id}_attending"
      click_button "मेरे उत्तर सहेजें"

      expect(page).to have_css("html[lang=hi]")
      expect(page).to have_content("धन्यवाद")
    end

    it "writes dates with Hindi month names from rails-i18n" do
      wedding.update!(rsvp_deadline_on: Date.new(2020, 2, 1))
      visit guest_rsvp_path(token: household.token)

      expect(page).to have_css("html[lang=hi]")
      expect(page).to have_content("01 फरवरी 2020")
    end

    it "renders a Devanagari name in Noto Sans Devanagari", js: true do
      visit guest_rsvp_path(token: household.token)

      expect(page).to have_content("आशा शर्मा")
      family = page.evaluate_script("getComputedStyle(document.querySelector('h1')).fontFamily")
      expect(family).to include("Noto Sans Devanagari")
      stylesheets = page.evaluate_script("Array.from(document.querySelectorAll('link[rel=stylesheet]')).map(l => l.href).join(' ')")
      expect(stylesheets).to include("Noto+Sans+Devanagari")
    end

    it "loads the Devanagari font even when the page is in English" do
      visit guest_rsvp_path(token: household.token, locale: "en")
      expect(page.html).to include("Noto+Sans+Devanagari")
    end
  end

  describe "organizer UI" do
    let(:user) { create(:user) }

    before do
      create(:membership, user:, wedding:)
      sign_in(user)
    end

    it "switches language and remembers it" do
      expect(page).to have_css("html[lang=en]")
      click_button "हिन्दी"

      expect(page).to have_css("html[lang=hi]")
      expect(user.reload.locale).to eq("hi")
      visit weddings_path
      expect(page).to have_css("html[lang=hi]")

      click_button "English"
      expect(page).to have_css("html[lang=en]")
      expect(user.reload.locale).to eq("en")
    end
  end
end

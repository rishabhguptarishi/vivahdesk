require "rails_helper"

RSpec.describe "Demo banner", type: :system do
  let(:user) { create(:user) }
  let(:text) { "Demo deployment. Do not send real invitations." }

  before { create(:membership, user:, wedding: create(:wedding)) }

  def with_demo_mode(value)
    original = ENV["DEMO_MODE"]
    value.nil? ? ENV.delete("DEMO_MODE") : ENV["DEMO_MODE"] = value
    yield
  ensure
    original.nil? ? ENV.delete("DEMO_MODE") : ENV["DEMO_MODE"] = original
  end

  it "shows on organizer pages when DEMO_MODE=true" do
    with_demo_mode("true") do
      sign_in(user)
      visit weddings_path
      expect(page).to have_content(text)
    end
  end

  it "shows in Hindi" do
    with_demo_mode("true") do
      sign_in(user)
      visit weddings_path(locale: "hi")
      expect(page).to have_content("डेमो डिप्लॉयमेंट। असली निमंत्रण न भेजें।")
    end
  end

  it "is absent when DEMO_MODE is unset or not true" do
    [ nil, "", "false" ].each do |value|
      with_demo_mode(value) do
        sign_in(user)
        visit weddings_path
        expect(page).to have_no_content(text)
      end
    end
  end
end

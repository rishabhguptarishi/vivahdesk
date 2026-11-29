require "rails_helper"

RSpec.describe "Change history after a guest or event is removed", type: :request do
  let(:user) { create(:user) }
  let(:wedding) { create(:wedding) }
  let(:household) { create(:household, wedding:, name: "Mehta family") }
  let(:event) { create(:event, wedding:, name: "Sangeet") }
  let(:guest) { create(:guest, household:, name: "Priya Mehta") }

  before do
    create(:membership, user:, wedding:)
    create(:event_invitation, household:, event:)
    Rsvps::Record.call(guest:, event:, status: "attending", source: "organizer", actor: user)
    RsvpChange.create!(wedding:, household:, kind: "token_regenerated", actor_label: "Asha Organizer")
    Rsvp.find_by!(guest:, event:).tap { |rsvp| Rsvp.where(id: rsvp.id).delete_all }
    sign_in(user)
  end

  %w[en hi].each do |locale|
    it "names the missing guest and event in #{locale} on the household history and the dashboard" do
      guest_text = I18n.t("weddings.households.history.removed_guest", locale:)
      event_text = I18n.t("weddings.households.history.removed_event", locale:)

      get edit_wedding_household_rsvp_path(wedding, household, locale:)
      expect(response.body).to include(guest_text, event_text)
      expect(response.body).not_to include(", :")

      get wedding_dashboard_path(wedding, locale:)
      expect(response.body).to include(guest_text, event_text, I18n.t("weddings.dashboards.show.kinds.token_regenerated", locale:))
      expect(response.body).to include("<title>#{I18n.t("weddings.dashboards.show.title", locale:)}")
    end
  end
end

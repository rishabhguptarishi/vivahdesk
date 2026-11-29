require "rails_helper"

RSpec.describe "Sharing links", type: :request do
  let(:user) { create(:user) }
  let(:wedding) { create(:wedding) }
  let!(:household) { create(:household, wedding: wedding, phone: "98765 43210") }

  before { create(:membership, user: user, wedding: wedding, role: "organizer") }

  describe "POST mark_shared" do
    before { sign_in(user) }

    it "sets link_shared_at and the unshared filter then excludes the household" do
      get wedding_households_path(wedding, unshared: "1")
      expect(response.body).to include(%(data-household="#{household.name}"))

      freeze_time do
        post mark_shared_wedding_household_path(wedding, household)
        expect(household.reload.link_shared_at).to eq(Time.current)
      end

      get wedding_households_path(wedding, unshared: "1")
      expect(response.body).not_to include(%(data-household="#{household.name}"))
    end

    it "answers a Turbo request with a stream that refreshes the row" do
      post mark_shared_wedding_household_path(wedding, household), as: :turbo_stream
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      expect(response.body).to include("household_#{household.id}")
    end

    it "redirects back to the list for a plain request" do
      post mark_shared_wedding_household_path(wedding, household)
      expect(response).to redirect_to(wedding_households_path(wedding))
    end

    it "does not find another wedding's household" do
      other = create(:household)
      post mark_shared_wedding_household_path(wedding, other)
      expect(response).to have_http_status(:not_found)
      expect(other.reload.link_shared_at).to be_nil
    end

    it "does not find a discarded household" do
      household.update!(discarded_at: Time.current)
      post mark_shared_wedding_household_path(wedding, household)
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "POST regenerate_link" do
    before { sign_in(user) }

    it "changes the token so the old one no longer resolves, and says so" do
      old = household.token
      post regenerate_link_wedding_household_path(wedding, household)
      expect(response).to redirect_to(wedding_households_path(wedding))
      expect(household.reload.token).not_to eq(old)
      expect(Household.find_by(token: old)).to be_nil
      expect(flash[:notice]).to include("no longer works")
      expect(household.rsvp_changes.where(kind: "token_regenerated").count).to eq(1)
    end

    it "does not find another wedding's household" do
      other = create(:household)
      old = other.token
      post regenerate_link_wedding_household_path(wedding, other)
      expect(response).to have_http_status(:not_found)
      expect(other.reload.token).to eq(old)
    end
  end

  describe "as a non-member" do
    it "gets 404 for both actions" do
      sign_in(create(:user))
      old = household.token
      post mark_shared_wedding_household_path(wedding, household)
      expect(response).to have_http_status(:not_found)
      post regenerate_link_wedding_household_path(wedding, household)
      expect(response).to have_http_status(:not_found)
      expect(household.reload.token).to eq(old)
      expect(household.link_shared_at).to be_nil
    end
  end

  describe "the guest list row" do
    before { sign_in(user) }

    it "shows the wa.me link, the copy source and the shared state" do
      get wedding_households_path(wedding)
      expect(response.body).to include("https://wa.me/919876543210?text=")
      expect(response.body).to include(CGI.escapeHTML(household.guest_url))
      expect(response.body).to include("Not shared")

      household.update!(link_shared_at: 2.days.ago)
      get wedding_households_path(wedding)
      expect(response.body).to include("Shared 2 days ago")
    end
  end

  describe "wedding settings" do
    it "lets an organizer edit the WhatsApp template" do
      sign_in(user)
      get edit_wedding_path(wedding)
      expect(response.body).to include("{household}", "{wedding}", "{link}")

      patch wedding_path(wedding), params: { wedding: { whatsapp_template: "Hi {household} {link}" } }
      expect(response).to redirect_to(wedding_path(wedding))
      expect(wedding.reload.whatsapp_template).to eq("Hi {household} {link}")
    end

    it "ignores unpermitted attributes such as the slug" do
      sign_in(user)
      slug = wedding.slug
      patch wedding_path(wedding), params: { wedding: { title: "New title", slug: "hijack" } }
      expect(wedding.reload.title).to eq("New title")
      expect(wedding.slug).to eq(slug)
    end

    it "re-renders on invalid input" do
      sign_in(user)
      patch wedding_path(wedding), params: { wedding: { title: "" } }
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "is a 404 for a non-member" do
      sign_in(create(:user))
      get edit_wedding_path(wedding)
      expect(response).to have_http_status(:not_found)
      patch wedding_path(wedding), params: { wedding: { whatsapp_template: "x" } }
      expect(response).to have_http_status(:not_found)
    end
  end
end

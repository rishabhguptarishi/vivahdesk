require "rails_helper"

RSpec.describe "Tenancy", type: :request do
  let(:user) { create(:user) }

  def sign_in(user)
    post session_path, params: { email: user.email }
    code = ActionMailer::Base.deliveries.last.text_part.body.to_s[/\b\d{6}\b/]
    post session_path, params: { email: user.email, code: code }
  end

  before { sign_in(user) }

  let(:valid_params) do
    { wedding: { title: "Asha & Ravi", starts_on: "2027-02-12", ends_on: "2027-02-14",
                 time_zone: "Asia/Kolkata", default_locale: "en" } }
  end

  it "makes the creator an owner" do
    expect { post weddings_path, params: valid_params }.to change(Wedding, :count).by(1)
    wedding = Wedding.last
    expect(response).to redirect_to(wedding_path(wedding))
    expect(wedding.memberships.find_by(user: user).role).to eq("owner")
  end

  it "re-renders with errors for invalid input" do
    valid_params[:wedding][:ends_on] = "2027-02-01"
    expect { post weddings_path, params: valid_params }.not_to change(Wedding, :count)
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "shows root with the user's weddings and a create link" do
    mine = create(:wedding, title: "Mine")
    create(:membership, user: user, wedding: mine)
    create(:wedding, title: "Not mine")
    get root_path
    follow_redirect!
    expect(response.body).to include("Mine", I18n.t("weddings.index.new"))
    expect(response.body).not_to include("Not mine")
  end

  it "shows a wedding the user belongs to" do
    wedding = create(:wedding)
    create(:membership, user: user, wedding: wedding)
    get wedding_path(wedding)
    expect(response).to have_http_status(:ok)
  end

  it "returns 404 for a wedding the user is not a member of" do
    other = create(:wedding)
    create(:membership, wedding: other)
    get wedding_path(other)
    expect(response).to have_http_status(:not_found)
  end

  it "returns 404 for a discarded wedding" do
    wedding = create(:wedding, discarded_at: Time.current)
    create(:membership, user: user, wedding: wedding)
    get wedding_path(wedding)
    expect(response).to have_http_status(:not_found)
  end

  it "renders the new form" do
    get new_wedding_path
    expect(response).to have_http_status(:ok)
  end
end

require "rails_helper"

RSpec.describe "Organizer language switch", type: :request do
  let(:user) { create(:user) }

  before { sign_in(user) }

  it "persists the chosen language on the user and returns to the page, dropping the locale param" do
    patch locale_path, params: { locale: "hi" }, headers: { "HTTP_REFERER" => "http://www.example.com/weddings?locale=en" }

    expect(user.reload.locale).to eq("hi")
    expect(response).to redirect_to("/weddings")
  end

  it "uses the saved language on later requests" do
    patch locale_path, params: { locale: "hi" }
    get weddings_path
    expect(response.body).to include('<html lang="hi">')
  end

  it "rejects a language that is not offered" do
    user.update!(locale: "en")
    patch locale_path, params: { locale: "fr" }

    expect(response).to have_http_status(:unprocessable_content)
    expect(user.reload.locale).to eq("en")
  end

  it "never redirects to another host" do
    patch locale_path, params: { locale: "hi" }, headers: { "HTTP_REFERER" => "https://evil.example/steal" }
    expect(response).to redirect_to(root_path)
  end

  it "ignores a same-host referer whose path starts with //" do
    patch locale_path, params: { locale: "hi" }, headers: { "HTTP_REFERER" => "http://www.example.com//evil.com/x" }
    expect(response).to redirect_to(root_path)
  end

  it "falls back to the default path when the referer query is malformed" do
    patch locale_path, params: { locale: "hi" }, headers: { "HTTP_REFERER" => "http://www.example.com/weddings?a[b=1&a[]=2&a[b]=3" }
    expect(response).to redirect_to(root_path)
    expect(user.reload.locale).to eq("hi")
  end

  it "requires CSRF protection" do
    ActionController::Base.allow_forgery_protection = true
    patch locale_path, params: { locale: "hi" }
    expect(response).not_to be_successful
    expect(user.reload.locale).not_to eq("hi")
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  it "needs a signed-in user" do
    delete session_path
    patch locale_path, params: { locale: "hi" }
    expect(response).to redirect_to(new_session_path)
  end

  it "shows the switch for the signed-in organizer" do
    get weddings_path
    expect(response.body).to include("हिन्दी", "English")
  end
end

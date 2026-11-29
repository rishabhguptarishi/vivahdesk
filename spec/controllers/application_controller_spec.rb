require "rails_helper"

RSpec.describe ApplicationController, type: :controller do
  controller do
    allow_unauthenticated_access

    def index
      render plain: I18n.locale.to_s
    end
  end

  it "uses params[:locale] when it is available" do
    get :index, params: { locale: "hi" }
    expect(response.body).to eq("hi")
  end

  it "ignores an unavailable locale and falls back to the default" do
    get :index, params: { locale: "fr" }
    expect(response.body).to eq("en")
  end

  it "defaults to English without a locale param" do
    get :index
    expect(response.body).to eq("en")
  end

  it "does not block older mobile browsers such as Android WebViews" do
    request.headers["User-Agent"] = "Mozilla/5.0 (Linux; Android 7.0; SM-G930V Build/NRD90M; wv) " \
      "AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/59.0.3071.125 Mobile Safari/537.36"
    get :index
    expect(response).to have_http_status(:ok)
  end
end

RSpec.describe ApplicationController, "user locale", type: :controller do
  controller do
    allow_unauthenticated_access

    def index
      render plain: I18n.locale.to_s
    end
  end

  let(:user) { create(:user, locale: "hi") }

  before do
    session_record = user.sessions.create!
    cookies.signed[:session_id] = session_record.id
  end

  it "uses the signed-in user's locale when no param is given" do
    get :index
    expect(response.body).to eq("hi")
  end

  it "prefers params[:locale] over the user's locale" do
    get :index, params: { locale: "en" }
    expect(response.body).to eq("en")
  end

  it "falls back to the default when the user's locale is blank" do
    user.update!(locale: nil)
    get :index
    expect(response.body).to eq("en")
  end
end

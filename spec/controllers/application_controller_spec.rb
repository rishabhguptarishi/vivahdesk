require "rails_helper"

RSpec.describe ApplicationController, type: :controller do
  controller do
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

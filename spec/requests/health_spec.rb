require "rails_helper"

RSpec.describe "Health and i18n base", type: :request do
  it "responds 200 on /up" do
    get "/up"
    expect(response).to have_http_status(:ok)
  end

  it "supports English and Hindi locales" do
    expect(I18n.available_locales).to eq(%i[en hi])
  end
end

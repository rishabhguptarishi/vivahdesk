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
end

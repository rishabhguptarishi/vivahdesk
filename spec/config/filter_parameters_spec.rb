require "rails_helper"

RSpec.describe "parameter filtering" do
  it "filters push endpoint and keys from logs" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    filtered = filter.filter("endpoint" => "https://fcm.googleapis.com/x", "keys" => { "p256dh" => "k1", "auth" => "k2" }, "name" => "ok")
    expect(filtered).to eq("endpoint" => "[FILTERED]", "keys" => { "p256dh" => "[FILTERED]", "auth" => "[FILTERED]" }, "name" => "ok")
  end
end

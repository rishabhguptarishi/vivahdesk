require "rails_helper"

RSpec.describe "Mail links and sender" do
  # Mirrors config/environments/production.rb: mail links come from config.x.
  around do |example|
    original = ActionMailer::Base.default_url_options
    x = Rails.configuration.x
    saved = [ x.app_host, x.app_protocol ]
    x.app_host = "weddings.example.org"
    x.app_protocol = "https"
    ActionMailer::Base.default_url_options = { host: x.app_host, protocol: x.app_protocol }
    example.run
  ensure
    x.app_host, x.app_protocol = saved
    ActionMailer::Base.default_url_options = original
  end

  it "points the export email link at APP_HOST" do
    export = WeddingExport.create!(wedding: create(:wedding), requested_by: create(:user))
    mail = WeddingExportMailer.ready(export)

    expect(mail.text_part.body.to_s).to include("https://weddings.example.org/")
  end

  it "points the invite email link at APP_HOST" do
    invite = MemberInvite.create!(wedding: create(:wedding), invited_by: create(:user), email: "x@example.com",
                                  role: "organizer", token_digest: SecureRandom.hex(8), expires_at: 1.day.from_now)
    mail = MemberInviteMailer.invitation(invite, "tok123")

    expect(mail.text_part.body.to_s).to include("https://weddings.example.org/")
  end

  it "uses a placeholder sender outside production" do
    expect(ApplicationMailer.default[:from]).to eq("noreply@example.com")
  end

  it "has production.rb build mail options from config.x" do
    source = Rails.root.join("config/environments/production.rb").read
    expect(source).to include("default_url_options = { host: config.x.app_host, protocol: config.x.app_protocol }")
  end
end

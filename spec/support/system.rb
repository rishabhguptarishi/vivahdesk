require "capybara/rspec"
require "capybara/cuprite"

Capybara.register_driver(:cuprite) do |app|
  Capybara::Cuprite::Driver.new(
    app,
    window_size: [ 390, 844 ],
    browser_options: { "no-sandbox" => nil },
    process_timeout: 20,
    headless: true
  )
end

Capybara.javascript_driver = :cuprite

RSpec.configure do |config|
  config.before(:each, type: :system) { driven_by :rack_test }
  config.before(:each, type: :system, js: true) { driven_by :cuprite }
end

module SystemHelpers
  # Signs in through the real email-code form (works for rack_test and Cuprite).
  def sign_in(user)
    visit new_session_path
    fill_in "email", with: user.email
    click_button "Send code"
    code = ActionMailer::Base.deliveries.last.text_part.body.to_s[/\b\d{6}\b/]
    fill_in "code", with: code
    click_button "Sign in"
    expect(page).to have_no_field("code")
  end
end

module GuestSystemHelpers
  # Logs a guest in through the real phone form (works for rack_test and Cuprite);
  # the code is read from the log sender.
  def guest_sign_in(wedding, phone, locale: nil)
    visit new_guest_login_path(invite_token: wedding.invite_token, locale:)
    fill_in "phone", with: phone
    find("input[type=submit]").click
    fill_in "code", with: Otp::LogSender.deliveries.last[:code]
    find("input[type=submit]").click
    expect(page).to have_no_field("code")
  end
end

RSpec.configure do |config|
  config.include GuestSystemHelpers, type: :system
end

RSpec.configure { |config| config.include SystemHelpers, type: :system }

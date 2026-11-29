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

require "rails_helper"

RSpec.describe "Account menu", type: :request do
  it "shows the signed-in email, a link to the weddings and sign out in the header" do
    user = create(:user, email: "organizer@example.com")
    sign_in(user)
    get weddings_path

    header = Nokogiri::HTML(response.body).at_css("header")
    expect(header.at_css("details summary[aria-label='Account']")).to be_present
    expect(header.text).to include("organizer@example.com")
    expect(header.at_css("a[href='#{weddings_path}']")).to be_present
    expect(header.at_css("form[action='#{session_path}'] input[name='_method'][value='delete']")).to be_present
  end

  it "is not shown when signed out" do
    get new_session_path
    expect(response.body).not_to include('aria-label="Account"')
  end
end

require "rails_helper"

RSpec.describe "Login numbers", type: :request do
  let(:wedding) { create(:wedding) }
  let(:token) { wedding.invite_token }
  let!(:household) { create(:household, wedding:) }
  let!(:raj) { create(:guest, household:, name: "Raj", phone: "+919876543210") }
  let!(:sita) { create(:guest, household:, name: "Sita") }

  before { guest_log_in(wedding, "9876543210") }

  it "lists the family's numbers with the own one marked" do
    get guest_rsvp_path(invite_token: token)
    expect(response.body).to include('id="login-numbers"', "+919876543210", "Raj", "logged in with this number")
    expect(response.body).not_to include("Remove Raj")
  end

  it "adds a number to an existing member and logs it masked" do
    post guest_login_numbers_path(invite_token: token), params: { guest_id: sita.id, phone: "98111 11222" }
    expect(response).to redirect_to(guest_rsvp_path(invite_token: token, anchor: "login-numbers"))
    expect(sita.reload.phone).to eq("+919811111222")
    expect(RsvpChange.last).to have_attributes(kind: "login_number_added", new_value: "Sita: +91 98•••••222")
    expect(RsvpChange.last.actor_label).to start_with("family (")
  end

  it "adds a new member with a number" do
    post guest_login_numbers_path(invite_token: token), params: { name: "Aarav", phone: "9811111333" }
    expect(household.guests.find_by(name: "Aarav")).to have_attributes(phone: "+919811111333", added_by_guest: true, age_group: "adult")
  end

  it "adds a new member when the form sends guest_id new" do
    post guest_login_numbers_path(invite_token: token), params: { guest_id: "new", name: "Aarav", phone: "9811111333" }
    expect(household.guests.find_by(name: "Aarav")).to have_attributes(phone: "+919811111333", added_by_guest: true)
  end

  [ "", "   " ].each do |blank|
    it "rejects a blank phone (#{blank.inspect}) for an existing member" do
      expect { post guest_login_numbers_path(invite_token: token), params: { guest_id: sita.id, phone: blank } }.not_to change(RsvpChange, :count)
      follow_redirect!
      expect(response.body).to include("valid mobile number")
      expect(response.body).not_to include("Added a login number")
      expect(sita.reload.phone).to be_nil
    end

    it "rejects a blank phone (#{blank.inspect}) for someone new" do
      expect { post guest_login_numbers_path(invite_token: token), params: { guest_id: "new", name: "Aarav", phone: blank } }
        .not_to change { [ Guest.count, RsvpChange.count ] }
      follow_redirect!
      expect(response.body).to include("valid mobile number")
    end
  end

  it "rejects an invalid number" do
    post guest_login_numbers_path(invite_token: token), params: { guest_id: sita.id, phone: "123" }
    follow_redirect!
    expect(response.body).to include("valid mobile number")
    expect(sita.reload.phone).to be_nil
  end

  it "refuses a number used by another family without naming it" do
    create(:guest, household: create(:household, wedding:, name: "Verma family"), name: "Anil", phone: "+919811111444")
    post guest_login_numbers_path(invite_token: token), params: { guest_id: sita.id, phone: "9811111444" }
    follow_redirect!
    expect(response.body).to include("already used by another guest")
    expect(response.body).not_to include("Verma", "Anil")
    expect(sita.reload.phone).to be_nil
  end

  it "cannot add a number to another family's member" do
    stranger = create(:guest, household: create(:household, wedding:))
    post guest_login_numbers_path(invite_token: token), params: { guest_id: stranger.id, phone: "9811111666" }
    expect(response).to have_http_status(:not_found)
    expect(stranger.reload.phone).to be_nil
  end

  it "removes another number but never the one logged in" do
    sita.update!(phone: "+919811111222")
    delete guest_login_number_path(invite_token: token, id: sita.id)
    expect(sita.reload.phone).to be_nil
    expect(RsvpChange.last).to have_attributes(kind: "login_number_removed", old_value: "Sita: +91 98•••••222")
    delete guest_login_number_path(invite_token: token, id: raj.id)
    expect(response).to have_http_status(:forbidden)
    expect(raj.reload.phone).to eq("+919876543210")
  end

  it "keeps the session after removing another number" do
    sita.update!(phone: "+919811111222")
    delete guest_login_number_path(invite_token: token, id: sita.id)
    get guest_rsvp_path(invite_token: token)
    expect(response).to have_http_status(:ok)
  end

  it "cannot touch another family's member" do
    stranger = create(:guest, household: create(:household, wedding:), phone: "+919811111555")
    delete guest_login_number_path(invite_token: token, id: stranger.id)
    expect(response).to have_http_status(:not_found)
    expect(stranger.reload.phone).to eq("+919811111555")
  end

  it "sends a visitor without a session to login" do
    reset!
    post guest_login_numbers_path(invite_token: token), params: { guest_id: sita.id, phone: "9811111222" }
    expect(response).to redirect_to(new_guest_login_path(invite_token: token))
    expect(sita.reload.phone).to be_nil
  end
end

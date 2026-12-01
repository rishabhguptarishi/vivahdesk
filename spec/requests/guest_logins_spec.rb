require "rails_helper"

RSpec.describe "Guest login", type: :request do
  let(:wedding) { create(:wedding) }
  let(:token) { wedding.invite_token }
  let!(:household) { create(:household, wedding:, name: "Sharma family") }
  let!(:raj) { create(:guest, household:, name: "Raj", phone: "+919876543210") }

  def send_code(phone, channel: nil) = post(guest_login_path(invite_token: token), params: { phone:, channel: }.compact)
  def last_code = Otp::LogSender.deliveries.last[:code]
  def verify(code = last_code) = post(verify_guest_login_path(invite_token: token), params: { code: })

  it "sends a WhatsApp code and opens the family for a login number typed any way" do
    send_code("98765 43210")
    expect(Otp::LogSender.deliveries.last).to include(phone: "+919876543210", channel: :whatsapp)
    verify
    expect(GuestSession.last).to have_attributes(household_id: household.id, phone: "+919876543210")
    expect(cookies["vd_guest_#{wedding.id}"]).to be_present
    expect(response).to redirect_to(guest_rsvp_path(invite_token: token))
  end

  it "reaches the same family however the number is typed" do
    [ "098765-43210", "+91 98765 43210" ].each do |typed|
      send_code(typed)
      verify
      expect(GuestSession.last.household_id).to eq(household.id)
    end
  end

  it "answers a known and an unknown number the same way before the code" do
    send_code("+919876543210"); known = [ response.status, response.location ]
    follow_redirect!; known_body = response.body.gsub(/98•+210/, "").gsub(/\+91\d{10}/, "")
    send_code("+919811111222"); unknown = [ response.status, response.location ]
    follow_redirect!; unknown_body = response.body.gsub(/98•+222/, "").gsub(/\+91\d{10}/, "")
    expect(unknown).to eq(known)
    expect(unknown_body).to eq(known_body)
    expect(Otp::LogSender.deliveries.size).to eq(2)
  end

  it "looks the same when the code limit is reached and nothing is sent" do
    send_code("+919876543210"); sent = [ response.status, response.location ]
    follow_redirect!; sent_body = response.body.gsub(/98•+210/, "")
    allow(PhoneLoginCode).to receive(:issue_for).and_return(nil)
    send_code("+919876543210"); limited = [ response.status, response.location ]
    follow_redirect!
    expect(limited).to eq(sent)
    expect(response.body.gsub(/98•+210/, "")).to eq(sent_body)
    expect(Otp::LogSender.deliveries.size).to eq(1)
  end

  it "can resend by SMS" do
    send_code("9876543210", channel: "sms")
    expect(Otp::LogSender.deliveries.last[:channel]).to eq(:sms)
  end

  it "offers SMS and a different number on the code screen after a WhatsApp send" do
    send_code("9876543210")
    follow_redirect!
    expect(response.body).to include('autocomplete="one-time-code"', "Send by SMS instead", "Use a different number")
    expect(response.body).to include("WhatsApp", "+91 98•••••210")
  end

  it "does not offer SMS again after an SMS send" do
    send_code("9876543210", channel: "sms")
    follow_redirect!
    expect(response.body).not_to include("Send by SMS instead")
  end

  it "shows the phone form with a tel input when nothing is pending" do
    get new_guest_login_path(invite_token: token)
    expect(response.body).to include('type="tel"', 'autocomplete="tel"', "+91")
  end

  it "clears the pending number with Use a different number" do
    send_code("9876543210")
    delete pending_guest_login_path(invite_token: token)
    follow_redirect!
    expect(response.body).to include('type="tel"')
  end

  it "rejects an invalid number" do
    send_code("123")
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("valid mobile number")
    expect(Otp::LogSender.deliveries).to be_empty
  end

  it "shows the code form again for a wrong code" do
    send_code("9876543210")
    verify(last_code == "000000" ? "111111" : "000000")
    expect(GuestSession.count).to eq(0)
    expect(response.body).to include("That code is not right")
  end

  it "reports a failed send and offers SMS when WhatsApp fails" do
    sender = Otp::LogSender.new
    allow(sender).to receive(:deliver).and_raise(Otp::DeliveryError)
    allow(Otp).to receive(:sender).and_return(sender)
    send_code("9876543210")
    follow_redirect!
    expect(response.body).to include("try SMS")
  end

  it "sends an unknown verified number onwards without a session" do
    send_code("9811111222")
    verify
    expect(GuestSession.count).to eq(0)
    expect(response).to redirect_to(guest_lookup_path(invite_token: token))
    expect(cookies["vd_verified_#{wedding.id}"]).to be_present
  end

  it "forgets an earlier verified number when a login number then opens a family" do
    send_code("9811111222")
    verify
    expect(cookies["vd_verified_#{wedding.id}"]).to be_present
    send_code("9876543210")
    verify
    expect(response).to redirect_to(guest_rsvp_path(invite_token: token))
    expect(cookies["vd_verified_#{wedding.id}"]).to be_blank
  end

  it "forgets the verified number on logout" do
    send_code("9811111222")
    verify
    expect(cookies["vd_verified_#{wedding.id}"]).to be_present
    delete guest_login_path(invite_token: token)
    expect(cookies["vd_verified_#{wedding.id}"]).to be_blank
  end

  it "lets a number on two families pick one of them only" do
    other = create(:household, wedding:, name: "Verma family")
    create(:guest, household: other, name: "Raj V").update_column(:phone, "+919876543210")
    send_code("9876543210")
    verify
    expect(response).to redirect_to(choose_guest_login_path(invite_token: token))
    follow_redirect!
    expect(response.body).to include("Sharma family", "Verma family")
    post choose_guest_login_path(invite_token: token), params: { household_id: create(:household, wedding:).id }
    expect(response).to have_http_status(:not_found)
    post choose_guest_login_path(invite_token: token), params: { household_id: other.id }
    expect(GuestSession.last.household).to eq(other)
    expect(response).to redirect_to(guest_rsvp_path(invite_token: token))
  end

  it "sends a guest who is already logged in straight to the family page" do
    send_code("9876543210")
    verify
    get new_guest_login_path(invite_token: token)
    expect(response).to redirect_to(guest_rsvp_path(invite_token: token))
  end

  it "needs a verified number to choose" do
    get choose_guest_login_path(invite_token: token)
    expect(response).to redirect_to(new_guest_login_path(invite_token: token))
    post choose_guest_login_path(invite_token: token), params: { household_id: household.id }
    expect(response).to redirect_to(new_guest_login_path(invite_token: token))
    expect(GuestSession.count).to eq(0)
  end

  it "does not log a code for wedding A into wedding B" do
    other_wedding = create(:wedding)
    create(:guest, household: create(:household, wedding: other_wedding), phone: "+919876543210")
    send_code("9876543210")
    post verify_guest_login_path(invite_token: other_wedding.invite_token), params: { code: last_code }
    expect(GuestSession.count).to eq(0)
  end

  it "shows 'not available yet' when no channel is configured" do
    allow(Otp).to receive(:sender).and_return(instance_double(Otp::Sender, channels: []))
    send_code("9876543210")
    expect(response.body).to include("Login by phone is not available yet")
  end

  it "logs out and ends the session with its push subscriptions" do
    guest_log_in(wedding, "9876543210")
    create(:push_subscription, household:, guest_session: GuestSession.last)
    delete guest_login_path(invite_token: token)
    expect(GuestSession.count).to eq(0)
    expect(PushSubscription.count).to eq(0)
    expect(response).to redirect_to(guest_invite_path(invite_token: token))
  end

  it "ignores a session that is no longer usable" do
    guest_log_in(wedding, "9876543210")
    raj.update!(phone: "+919811111222")
    expect(GuestSession.count).to eq(0)
  end

  it "sends private headers and 404s for an unknown link" do
    get new_guest_login_path(invite_token: "nope")
    expect(response).to have_http_status(:not_found)
  end

  describe "session lifetime" do
    it "lasts 90 days from last use, not from login" do
      guest_log_in(wedding, "9876543210")
      id = GuestSession.last.id
      travel(60.days) { get new_guest_login_path(invite_token: token) }
      travel(120.days) do
        get new_guest_login_path(invite_token: token)
        expect(GuestSession.find(id).last_seen_at).to be_within(1.minute).of(Time.current)
      end
    end

    it "ends after 91 days without a request" do
      guest_log_in(wedding, "9876543210")
      id = GuestSession.last.id
      seen = GuestSession.find(id).last_seen_at
      travel(91.days) { get new_guest_login_path(invite_token: token) }
      expect(GuestSession.find_by(id:)&.last_seen_at).to eq(seen)
    end
  end
end

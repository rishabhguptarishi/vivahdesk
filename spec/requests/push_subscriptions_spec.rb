require "rails_helper"

RSpec.describe "Guest push subscriptions", type: :request do
  let(:wedding) { create(:wedding) }
  let(:household) { create(:household, wedding:) }
  let!(:raj) { create(:guest, household:, name: "Raj", phone: "+919876543210") }
  let(:endpoint) { "https://fcm.googleapis.com/fcm/send/abc123" }
  let(:body) { { endpoint:, keys: { p256dh: "p" * 87, auth: "a" * 22 } } }
  let(:path) { guest_push_subscription_path(invite_token: wedding.invite_token) }

  before { guest_log_in(wedding, "9876543210") }

  def post_json(url = path, payload = body) = post(url, params: payload.to_json, headers: { "CONTENT_TYPE" => "application/json" })

  def delete_json(url = path, payload = { endpoint: }) = delete(url, params: payload.to_json, headers: { "CONTENT_TYPE" => "application/json" })

  it "stores a subscription for the household and the guest session" do
    expect { post_json }.to change { household.push_subscriptions.count }.by(1)
    expect(response).to have_http_status(:created)
    expect(household.push_subscriptions.first).to have_attributes(endpoint:, p256dh: "p" * 87, auth: "a" * 22, locale: household.locale,
                                                                  guest_session: GuestSession.last)
  end

  it "uses the requested locale" do
    post_json("#{path}?locale=hi")
    expect(household.push_subscriptions.first.locale).to eq("hi")
  end

  it "upserts by endpoint and moves a device to the session that subscribed last" do
    other = create(:household, wedding:)
    create(:push_subscription, household: other, endpoint:)
    expect { post_json }.not_to change(PushSubscription, :count)
    expect(PushSubscription.find_by!(endpoint:)).to have_attributes(household:, guest_session: GuestSession.last)
  end

  it "ends the old subscriptions when the browser logs in again" do
    post_json
    guest_log_in(wedding, "9876543210")
    expect(PushSubscription.count).to eq(0)
  end

  it "rejects a non-https endpoint" do
    expect { post_json(path, body.merge(endpoint: "http://fcm.googleapis.com/abc")) }.not_to change(PushSubscription, :count)
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "rejects missing keys" do
    post_json(path, { endpoint: })
    expect(response).to have_http_status(:unprocessable_content)
    expect(PushSubscription.count).to eq(0)
  end

  it "unsubscribes by endpoint, only the caller's own" do
    post_json
    other = create(:household, wedding:)
    create(:push_subscription, household: other, endpoint: "https://fcm.googleapis.com/fcm/send/other")
    delete_json(path, { endpoint: "https://fcm.googleapis.com/fcm/send/other" })
    expect(PushSubscription.count).to eq(2)
    expect { delete_json }.to change(PushSubscription, :count).by(-1)
    expect(response).to have_http_status(:no_content)
  end

  it "retries once when a concurrent request stored the endpoint first" do
    calls = 0
    allow_any_instance_of(PushSubscription).to receive(:save).and_wrap_original do |original, *args|
      calls += 1
      raise ActiveRecord::RecordNotUnique if calls == 1
      original.call(*args)
    end
    post_json
    expect(response).to have_http_status(:created)
  end

  it "returns the neutral 404 for an unknown link and creates nothing" do
    expect { post_json(guest_push_subscription_path(invite_token: "nope")) }.not_to change(PushSubscription, :count)
    expect(response).to have_http_status(:not_found)
    delete_json(guest_push_subscription_path(invite_token: "nope"))
    expect(response).to have_http_status(:not_found)
  end

  it "sends a visitor without a session to login and creates nothing" do
    reset!
    expect { post_json }.not_to change(PushSubscription, :count)
    expect(response).to redirect_to(new_guest_login_path(invite_token: wedding.invite_token))
  end

  it "stores nothing for a discarded household" do
    household.update!(discarded_at: Time.current)
    expect { post_json }.not_to change(PushSubscription, :count)
    expect(response).to redirect_to(new_guest_login_path(invite_token: wedding.invite_token))
  end

  it "sends private headers" do
    post_json
    expect(response.headers["Referrer-Policy"]).to eq("no-referrer")
  end

  describe "CSRF" do
    # Enabled only after the (form-based) login in the outer before hook.
    after { ActionController::Base.allow_forgery_protection = false }

    it "rejects a post without the token and accepts one with it" do
      ActionController::Base.allow_forgery_protection = true
      post_json
      expect(response).to have_http_status(:unprocessable_content)
      expect(PushSubscription.count).to eq(0)

      get guest_rsvp_path(invite_token: wedding.invite_token)
      token = response.body[/name="csrf-token" content="([^"]+)"/, 1]
      post path, params: body.to_json, headers: { "CONTENT_TYPE" => "application/json", "X-CSRF-Token" => token }
      expect(response).to have_http_status(:created)
    end
  end

  describe "the reminders button" do
    it "is absent without VAPID keys" do
      get guest_rsvp_path(invite_token: wedding.invite_token)
      expect(response.body).not_to include('data-controller="push"')
      expect(response.body).not_to include("vapid-public-key")
    end

    it "shows with the key meta tag and the iPhone hint when VAPID is configured" do
      allow(Push).to receive(:enabled?).and_return(true)
      allow(Push).to receive(:public_key).and_return("PUBKEY")
      get guest_rsvp_path(invite_token: wedding.invite_token)
      expect(response.body).to include('data-controller="push"', 'name="vapid-public-key"', "PUBKEY", "Home Screen")
    end

    it "renders the hint in Hindi" do
      allow(Push).to receive(:enabled?).and_return(true)
      allow(Push).to receive(:public_key).and_return("PUBKEY")
      get guest_rsvp_path(invite_token: wedding.invite_token, locale: "hi")
      expect(response.body).to include("होम स्क्रीन")
    end
  end

  it "serves the service worker" do
    get "/service-worker.js"
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("addEventListener(\"push\"", "notificationclick")
  end
end

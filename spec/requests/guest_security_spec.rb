require "rails_helper"

RSpec.describe "Guest page protection", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:wedding) { create(:wedding, title: "Asha & Ravi") }
  let(:household) { create(:household, wedding:, name: "Secret Family") }
  let!(:event) { create(:event, wedding:, name: "Sangeet") }
  let!(:guest) { create(:guest, household:, name: "Hidden Guest") }

  def page(token, **params) = get(guest_rsvp_path(token:, **params))

  describe "neutral invalid page" do
    it "is identical for garbage, regenerated, discarded household and discarded wedding tokens" do
      page("garbage")
      expect(response).to have_http_status(:not_found)
      baseline = response.body
      expect(baseline).not_to include("Asha", "Secret Family")

      old_token = household.token
      household.regenerate_token!(actor: create(:user))
      page(old_token)
      expect(response).to have_http_status(:not_found)
      expect(response.body).to eq(baseline)

      household.update!(discarded_at: Time.current)
      page(household.token)
      expect(response).to have_http_status(:not_found)
      expect(response.body).to eq(baseline)

      household.update!(discarded_at: nil)
      wedding.update_column(:discarded_at, Time.current)
      page(household.token)
      expect(response).to have_http_status(:not_found)
      expect(response.body).to eq(baseline)
    end

    it "applies an available locale param and ignores an unavailable one" do
      page("garbage", locale: "hi")
      expect(response.body).to include('lang="hi"')

      page("garbage", locale: "xx")
      expect(response.body).to include('lang="en"')
    end
  end

  describe "headers" do
    def expect_private_headers
      expect(response.headers["X-Robots-Tag"]).to eq("noindex, nofollow")
      expect(response.headers["Referrer-Policy"]).to eq("no-referrer")
    end

    it "are sent on the page, PATCH responses and the 404" do
      page(household.token)
      expect_private_headers
      expect(response.body).to include('<meta name="robots" content="noindex,nofollow">')

      patch guest_rsvp_path(token: household.token), params: { answers: {} }
      expect_private_headers

      wedding.update!(rsvp_deadline_on: Date.yesterday)
      patch guest_rsvp_path(token: household.token), params: { answers: {} }
      expect(response).to have_http_status(:forbidden)
      expect_private_headers

      page("garbage")
      expect_private_headers
    end
  end

  describe "Open Graph previews" do
    def head = response.body[%r{<head>.*</head>}m]

    it "carry the wedding title and dates, never household or guest names" do
      page(household.token)

      expect(head).to include('<meta property="og:title" content="Asha &amp; Ravi">')
      expect(head).to include('<meta property="og:type" content="website">')
      expect(head).to match(/og:description" content="[^"]*February 12, 2027[^"]*February 14, 2027/)
      expect(head).not_to include("Secret Family", "Hidden Guest")
      expect(head).not_to include("og:image")
    end

    it "include an absolute cover image url only when attached" do
      wedding.cover_image.attach(io: StringIO.new(File.binread(Rails.root.join("public/icon.png"))),
                                 filename: "cover.png", content_type: "image/png")
      page(household.token)

      expect(head).to match(%r{og:image" content="http://www\.example\.com/rails/active_storage/[^"]+cover\.png"})
      expect(head).not_to include("Secret Family", "Hidden Guest")
    end
  end

  describe "privacy notice" do
    it "is shown on the form, read-only and confirmation views" do
      page(household.token)
      expect(response.body).to include("What we keep")

      page(household.token, done: 1)
      expect(response.body).to include("What we keep")

      wedding.update!(rsvp_deadline_on: Date.yesterday)
      page(household.token)
      expect(response.body).to include("What we keep", "organizers")
    end
  end

  describe "input limits" do
    it "shows an error for a 101-character guest name and saves nothing" do
      patch guest_rsvp_path(token: household.token),
            params: { response: "attending", travel: { arrival_on: "2027-02-10" }, members: { "0" => { name: "x" * 101 } } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("too long")
      expect(household.guests.count).to eq(1)
      expect(household.reload.response).to eq("pending")
    end

    it "rejects over-long dietary notes without a 500" do
      patch guest_rsvp_path(token: household.token),
            params: { response: "declined", dietary_note: "y" * 501 }

      expect(response).to have_http_status(:unprocessable_content)
      expect(household.reload.dietary_note).to be_nil
    end
  end

  describe "#safe_map_url" do
    it "returns http(s) urls only" do
      helper = ApplicationController.helpers
      event.update_column(:map_url, "javascript:alert(1)")
      expect(helper.safe_map_url(event.reload)).to be_nil

      event.update_column(:map_url, "https://maps.example.com/x")
      expect(helper.safe_map_url(event.reload)).to eq("https://maps.example.com/x")

      event.update_column(:map_url, "not a url")
      expect(helper.safe_map_url(event.reload)).to be_nil
    end

    it "does not render an unsafe link on the page" do
      event.update_column(:map_url, "javascript:alert(1)")
      page(household.token)

      expect(response.body).not_to include("javascript:")
    end
  end

  describe "rate limiting" do
    # Throttle windows are aligned to the clock minute; freezing at the start of
    # one keeps a slow example from straddling a boundary and resetting a counter.
    around do |example|
      original = Rack::Attack.cache.store
      Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
      travel_to(Time.current.beginning_of_minute) { example.run }
    ensure
      Rack::Attack.cache.store = original
    end

    def page_from(ip, token) = get(guest_rsvp_path(token:), env: { "REMOTE_ADDR" => ip })

    it "throttles one IP after 60 requests a minute with a neutral 429" do
      60.times { |i| page_from("9.9.9.9", "t#{i}") }
      expect(response).to have_http_status(:not_found)

      page_from("9.9.9.9", "t61")
      expect(response).to have_http_status(:too_many_requests)
      expect(response.headers["X-Robots-Tag"]).to eq("noindex, nofollow")
      expect(response.headers["Referrer-Policy"]).to eq("no-referrer")
      expect(response.body).not_to include("Asha")

      page_from("8.8.8.8", "t62")
      expect(response).to have_http_status(:not_found)
    end

    it "throttles one token after 30 requests from any IPs, leaving others alone" do
      30.times { |i| page_from("10.0.0.#{i + 1}", household.token) }
      expect(response).to have_http_status(:ok)

      page_from("10.0.1.1", household.token)
      expect(response).to have_http_status(:too_many_requests)

      page_from("10.0.1.1", "another")
      expect(response).to have_http_status(:not_found)
    end

    it "throttles one invite link after 300 requests a minute" do
      invite = wedding.invite_token
      300.times { |i| get guest_invite_path(invite_token: invite), env: { "REMOTE_ADDR" => "10.3.#{i / 50}.#{i % 50 + 1}" } }
      expect(response).to have_http_status(:ok)

      get guest_invite_path(invite_token: invite), env: { "REMOTE_ADDR" => "10.4.0.1" }
      expect(response).to have_http_status(:too_many_requests)
    end

    it "limits code sends to 10 an hour per IP and invite link" do
      path = guest_login_path(invite_token: wedding.invite_token)
      send_code = ->(ip) { post path, params: { phone: "9876543210" }, env: { "REMOTE_ADDR" => ip } }
      10.times { send_code.call("7.7.7.7") }
      expect(response).to have_http_status(:found)

      send_code.call("7.7.7.7")
      expect(response).to have_http_status(:too_many_requests)

      send_code.call("7.7.7.8")
      expect(response).to have_http_status(:found)
    end

    it "limits code checks to 30 per 10 minutes per IP" do
      path = verify_guest_login_path(invite_token: wedding.invite_token)
      30.times { post path, params: { code: "123456" }, env: { "REMOTE_ADDR" => "6.6.6.6" } }
      expect(response).to have_http_status(:found)

      post path, params: { code: "123456" }, env: { "REMOTE_ADDR" => "6.6.6.6" }
      expect(response).to have_http_status(:too_many_requests)
    end

    it "counts format and trailing-slash variants against the same token" do
      30.times { |i| get "/i/#{household.token}", env: { "REMOTE_ADDR" => "10.1.0.#{i + 1}" } }
      expect(response).to have_http_status(:ok)

      get "/i/#{household.token}.json", env: { "REMOTE_ADDR" => "10.1.1.1" }
      expect(response).to have_http_status(:too_many_requests)
      get "/i/#{household.token}/", env: { "REMOTE_ADDR" => "10.1.1.2" }
      expect(response).to have_http_status(:too_many_requests)
      get "//i/#{household.token}", env: { "REMOTE_ADDR" => "10.1.1.3" }
      expect(response).to have_http_status(:too_many_requests)
    end

    it "matches percent-encoded tokens against the token counter" do
      30.times { |i| get "/i/#{household.token}", env: { "REMOTE_ADDR" => "10.2.0.#{i + 1}" } }
      first = format("%%%02X", household.token[0].ord)

      get "/i/#{first}#{household.token[1..]}", env: { "REMOTE_ADDR" => "10.2.1.1" }
      expect(response).to have_http_status(:too_many_requests)
    end

    it "counts encoded and malformed guest paths against the IP counter" do
      60.times { |i| get "/i/%41#{i}", env: { "REMOTE_ADDR" => "5.5.5.5" } }
      expect(response).to have_http_status(:not_found)

      get "/i/%41x", env: { "REMOTE_ADDR" => "5.5.5.5" }
      expect(response).to have_http_status(:too_many_requests)

      # The test client refuses malformed URIs, so go through the Rack app directly.
      %w[/i/%ZZ /i/%FF%FE].each do |path|
        env = Rack::MockRequest.env_for("/", "REMOTE_ADDR" => "5.5.5.6").merge("PATH_INFO" => path)
        status, = Rack::Attack.new(->(_) { [ 200, {}, [] ] }).call(env)
        expect(status).to eq(200)
      end
    end

    it "is not evaded by forged X-Forwarded-For headers" do
      forged = { "REMOTE_ADDR" => "6.6.6.6", "HTTP_X_FORWARDED_FOR" => "1.1.1.1" }
      60.times { |i| get "/i/f#{i}", env: forged.merge("HTTP_X_FORWARDED_FOR" => "1.1.1.#{i}") }
      expect(response).to have_http_status(:not_found)

      get "/i/f61", env: forged
      expect(response).to have_http_status(:too_many_requests)
    end

    it "does not throttle other paths" do
      70.times { get "/up", env: { "REMOTE_ADDR" => "7.7.7.7" } }
      expect(response).to have_http_status(:ok)

      70.times { get "/session/new", env: { "REMOTE_ADDR" => "7.7.7.7" } }
      expect(response).to have_http_status(:ok)
    end
  end
end

require "rails_helper"

RSpec.describe "Guest page protection", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:wedding) { create(:wedding, title: "Asha & Ravi") }
  let(:household) { create(:household, wedding:, name: "Secret Family") }
  let!(:event) { create(:event, wedding:, name: "Sangeet") }
  let!(:guest) { create(:guest, household:, name: "Hidden Guest", phone: "+919876543210") }

  def page(token = wedding.invite_token, **params) = get(guest_rsvp_path(invite_token: token, **params))

  def log_in = guest_log_in(wedding, "9876543210")

  describe "neutral invalid page" do
    it "is identical for garbage and deleted-wedding links" do
      page("garbage")
      expect(response).to have_http_status(:not_found)
      baseline = response.body
      expect(baseline).not_to include("Asha", "Secret Family")

      wedding.update_column(:discarded_at, Time.current)
      page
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

    it "are sent on the page, PATCH responses, the login redirect and the 404" do
      page
      expect_private_headers

      log_in
      page
      expect_private_headers
      expect(response.body).to include('<meta name="robots" content="noindex,nofollow">')

      patch guest_rsvp_path(invite_token: wedding.invite_token), params: { answers: {} }
      expect_private_headers

      wedding.update!(rsvp_deadline_on: Date.yesterday)
      patch guest_rsvp_path(invite_token: wedding.invite_token), params: { answers: {} }
      expect(response).to have_http_status(:forbidden)
      expect_private_headers

      page("garbage")
      expect_private_headers
    end
  end

  describe "Open Graph previews" do
    def head = response.body[%r{<head>.*</head>}m]

    it "carry the wedding title and dates, never household or guest names" do
      log_in
      page

      expect(head).to include('<meta property="og:title" content="Asha &amp; Ravi">')
      expect(head).to include('<meta property="og:type" content="website">')
      expect(head).to match(/og:description" content="[^"]*February 12, 2027[^"]*February 14, 2027/)
      expect(head).not_to include("Secret Family", "Hidden Guest")
      expect(head).not_to include("og:image")
    end

    it "include an absolute cover image url only when attached" do
      wedding.cover_image.attach(io: StringIO.new(File.binread(Rails.root.join("public/icon.png"))),
                                 filename: "cover.png", content_type: "image/png")
      log_in
      page

      expect(head).to match(%r{og:image" content="http://www\.example\.com/rails/active_storage/[^"]+cover\.png"})
      expect(head).not_to include("Secret Family", "Hidden Guest")
    end
  end

  describe "privacy notice" do
    it "is shown on the form, read-only and confirmation views" do
      log_in
      page
      expect(response.body).to include("What we keep")

      page(done: 1)
      expect(response.body).to include("What we keep")

      wedding.update!(rsvp_deadline_on: Date.yesterday)
      page
      expect(response.body).to include("What we keep", "organizers")
    end
  end

  describe "privacy notice wording" do
    it "says login numbers are seen in full only by the family and hosts, and partly hidden by anyone else" do
      log_in
      page
      expect(response.body).to include("seen in full only by your family and the hosts", "partly hidden")
    end
  end

  describe "CSRF on guest forms" do
    after { ActionController::Base.allow_forgery_protection = false }

    def csrf_token
      get new_guest_login_path(invite_token: wedding.invite_token)
      Nokogiri::HTML(response.body).at_css("meta[name=csrf-token]")["content"]
    end

    it "accepts a valid token even with Origin: null (no-referrer pages), and rejects a missing one" do
      ActionController::Base.allow_forgery_protection = true
      token = csrf_token
      log_in_form = { invite_token: wedding.invite_token }

      post guest_lookup_path(**log_in_form), params: { name: "x", authenticity_token: token }, headers: { "Origin" => "null" }
      expect(response).not_to have_http_status(:unprocessable_content)

      post guest_lookup_path(**log_in_form), params: { name: "x" }, headers: { "Origin" => "null" }
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe "input limits" do
    it "shows an error for a 101-character guest name and saves nothing" do
      log_in
      patch guest_rsvp_path(invite_token: wedding.invite_token),
            params: { response: "attending", travel: { arrival_on: "2027-02-10" }, members: { "0" => { name: "x" * 101 } } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("too long")
      expect(household.guests.count).to eq(1)
      expect(household.reload.response).to eq("pending")
    end

    it "rejects over-long dietary notes without a 500" do
      log_in
      patch guest_rsvp_path(invite_token: wedding.invite_token),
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
      log_in
      page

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

    def page_from(ip, token) = get(guest_rsvp_path(invite_token: token), env: { "REMOTE_ADDR" => ip })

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

    it "no longer counts or serves the old /i/ paths" do
      70.times { |i| get "/i/t#{i}", env: { "REMOTE_ADDR" => "5.5.5.5" } }
      expect(response).to have_http_status(:not_found)
    end

    it "counts format, trailing-slash and encoded variants against the same invite link" do
      invite = wedding.invite_token
      300.times { |i| get "/w/#{invite}", env: { "REMOTE_ADDR" => "10.1.#{i / 50}.#{i % 50 + 1}" } }
      expect(response).to have_http_status(:ok)

      get "/w/#{invite}/", env: { "REMOTE_ADDR" => "10.2.0.1" }
      expect(response).to have_http_status(:too_many_requests)
      first = format("%%%02X", invite[0].ord)
      get "/w/#{first}#{invite[1..]}", env: { "REMOTE_ADDR" => "10.2.0.2" }
      expect(response).to have_http_status(:too_many_requests)
    end

    it "is not evaded by forged X-Forwarded-For headers" do
      forged = { "REMOTE_ADDR" => "6.6.6.6", "HTTP_X_FORWARDED_FOR" => "1.1.1.1" }
      60.times { |i| get "/w/f#{i}", env: forged.merge("HTTP_X_FORWARDED_FOR" => "1.1.1.#{i}") }
      expect(response).to have_http_status(:not_found)

      get "/w/f61", env: forged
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

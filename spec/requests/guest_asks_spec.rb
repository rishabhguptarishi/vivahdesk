require "rails_helper"

RSpec.describe "Guest Ask", type: :request, ask: true do
  let(:wedding) { create(:wedding) }
  let(:household) { create(:household, wedding:, name: "Sharma family") }
  let!(:raj) { create(:guest, household:, name: "Raj", phone: "+919876543210") }
  let(:turbo) { { "Accept" => "text/vnd.turbo-stream.html" } }

  before { guest_log_in(wedding, "9876543210") }

  def ask(text, headers: turbo)
    post guest_asks_path(invite_token: wedding.invite_token), params: { ask_question: { question: text } }, headers:
  end

  it "creates a pending question scoped to the link's household and enqueues the job" do
    expect { ask("When is the haldi?") }.to have_enqueued_job(AskJob)
    question = AskQuestion.last
    expect(question).to have_attributes(status: "pending", household:, user: nil, wedding:)
    expect(AskJob).to have_been_enqueued.with(question.id, "en")
    expect(response).to have_http_status(:ok)
    expect(verified_stream(signed_stream_names(response.body).sole)).to eq(question.to_gid_param)
  end

  it "uses the household's language" do
    household.update!(locale: "hi")
    ask("हल्दी कब है?")
    expect(AskJob).to have_been_enqueued.with(AskQuestion.last.id, "hi")
  end

  it "keeps the same private headers and neutral 404 as the guest page" do
    ask("Hi")
    expect(response.headers).to include("X-Robots-Tag" => "noindex, nofollow", "Referrer-Policy" => "no-referrer")
    expect { post guest_asks_path(invite_token: "nope"), params: { ask_question: { question: "Hi" } }, headers: turbo }.not_to have_enqueued_job(AskJob)
    expect(response).to have_http_status(:not_found)
  end

  it "sends a visitor without a session to login and creates nothing" do
    reset!
    expect { ask("Hi") }.not_to have_enqueued_job(AskJob)
    expect(response).to redirect_to(new_guest_login_path(invite_token: wedding.invite_token))
    expect(AskQuestion.count).to eq(0)
  end

  it "creates nothing once the family is discarded" do
    household.discard!
    expect { ask("Hi") }.not_to have_enqueued_job(AskJob)
    expect(response).to redirect_to(new_guest_login_path(invite_token: wedding.invite_token))
  end

  it "checks the CSRF token" do
    ActionController::Base.allow_forgery_protection = true
    expect { ask("Hi") }.not_to have_enqueued_job(AskJob)
    expect(response).to have_http_status(:unprocessable_content)
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  it "answers 429 over the limit and creates nothing" do
    allow(Ask::RateLimiter).to receive(:allow?).with("ask:household:#{household.id}").and_return(false)
    expect { ask("Hi") }.not_to have_enqueued_job(AskJob)
    expect(response).to have_http_status(:too_many_requests)
    expect(response.body).to include(I18n.t("asks.rate_limited"))
    expect(AskQuestion.count).to eq(0)
  end

  it "rejects a blank question" do
    expect { ask("") }.not_to have_enqueued_job(AskJob)
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "is a 404 when Ask is not configured" do
    allow(Ask).to receive(:enabled?).and_return(false)
    expect { ask("Hi") }.not_to have_enqueued_job(AskJob)
    expect(response).to have_http_status(:not_found)
  end

  it "ignores any household or wedding id in the params" do
    other = create(:household, wedding: create(:wedding))
    post guest_asks_path(invite_token: wedding.invite_token), params: { ask_question: { question: "Hi", household_id: other.id, wedding_id: other.wedding_id } }, headers: turbo
    expect(AskQuestion.last).to have_attributes(household:, wedding:)
  end

  it "does not count an invalid question against the rate limit" do
    expect(Ask::RateLimiter).not_to receive(:allow?)
    ask("")
  end

  describe "the status endpoint" do
    it "returns the final partial for the household's answered question" do
      question = create(:ask_question, wedding:, household:, answer: "Haldi is on the 10th", status: "answered")
      get guest_ask_path(invite_token: wedding.invite_token, id: question.id)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Haldi is on the 10th")
      expect(response.headers["Referrer-Policy"]).to eq("no-referrer")
    end

    it "is a 404 for another household's question and for an unknown link" do
      other = create(:ask_question, wedding:, household: create(:household, wedding:), answer: "x", status: "answered")
      get guest_ask_path(invite_token: wedding.invite_token, id: other.id)
      expect(response).to have_http_status(:not_found)
      get guest_ask_path(invite_token: "nope", id: other.id)
      expect(response).to have_http_status(:not_found)
    end

    it "is never cached, whether pending or finished" do
      get guest_ask_path(invite_token: wedding.invite_token, id: create(:ask_question, wedding:, household:).id)
      expect(response.headers["Cache-Control"]).to include("no-store")
      get guest_ask_path(invite_token: wedding.invite_token, id: create(:ask_question, wedding:, household:, answer: "x", status: "answered").id)
      expect(response.headers["Cache-Control"]).to include("no-store")
    end

    it "treats a stale pending question as failed" do
      question = create(:ask_question, wedding:, household:, created_at: 4.minutes.ago)
      get guest_ask_path(invite_token: wedding.invite_token, id: question.id)
      expect(response.body).to include(I18n.t("ask.fallback.stale"))
    end
  end

  describe "the box on the guest page" do
    it "shows only this household's last 5 questions" do
      6.times { |i| create(:ask_question, wedding:, household:, question: "Ours #{i}", answer: "Answer #{i}", status: "answered") }
      create(:ask_question, wedding:, household: create(:household, wedding:), question: "Neighbour q", answer: "x", status: "answered")
      get guest_rsvp_path(invite_token: wedding.invite_token)
      expect(response.body).to include("Ours 5", "Answer 5", "Ours 1", %(action="#{guest_asks_path(invite_token: wedding.invite_token)}"))
      expect(response.body).not_to include("Ours 0", "Neighbour q")
    end

    it "is hidden without an API key" do
      allow(Ask).to receive(:enabled?).and_return(false)
      get guest_rsvp_path(invite_token: wedding.invite_token)
      expect(response.body).not_to include(guest_asks_path(invite_token: wedding.invite_token))
    end

    it "subscribes only to its own pending question's stream" do
      mine = create(:ask_question, wedding:, household:, question: "Pending one")
      create(:ask_question, wedding:, household: create(:household, wedding:), question: "Not mine")
      get guest_rsvp_path(invite_token: wedding.invite_token)
      streams = signed_stream_names(response.body).map { |s| verified_stream(s) }
      expect(streams).to eq([ mine.to_gid_param ])
    end
  end
end

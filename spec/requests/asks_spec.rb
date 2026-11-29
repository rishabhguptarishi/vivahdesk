require "rails_helper"

RSpec.describe "Organizer Ask", type: :request, ask: true do
  let(:wedding) { create(:wedding) }
  let(:owner) { create(:user) }
  let(:organizer) { create(:user) }
  let!(:owner_membership) { create(:membership, user: owner, wedding:, role: "owner") }
  let!(:organizer_membership) { create(:membership, user: organizer, wedding:, role: "organizer") }
  let(:turbo) { { "Accept" => "text/vnd.turbo-stream.html" } }

  def ask(text, as: organizer, wedding: self.wedding, headers: turbo)
    sign_in(as)
    post wedding_asks_path(wedding), params: { ask_question: { question: text } }, headers:
  end

  it "creates a pending question for the asker, enqueues the job and subscribes to its stream" do
    expect { ask("Who is coming?") }.to have_enqueued_job(AskJob)
    question = AskQuestion.last
    expect(question).to have_attributes(status: "pending", user: organizer, household: nil, wedding:, question: "Who is coming?")
    expect(AskJob).to have_been_enqueued.with(question.id, "en")
    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("text/vnd.turbo-stream.html")
    expect(verified_stream(signed_stream_names(response.body).sole)).to eq(question.to_gid_param)
  end

  it "passes the asker's locale to the job" do
    organizer.update!(locale: "hi")
    ask("कौन आ रहा है?")
    expect(AskJob).to have_been_enqueued.with(AskQuestion.last.id, "hi")
  end

  it "lets an owner ask too" do
    expect { ask("Hi", as: owner) }.to change { AskQuestion.where(user: owner).count }.by(1)
  end

  it "works without Turbo, redirecting back with a notice" do
    sign_in(organizer)
    post wedding_asks_path(wedding), params: { ask_question: { question: "Hi" } }
    expect(response).to redirect_to(wedding_path(wedding))
  end

  it "shows a validation message, creates nothing and enqueues nothing for a blank or long question" do
    expect { ask("  ") }.not_to have_enqueued_job(AskJob)
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include(AskQuestion.new.tap(&:valid?).errors.full_messages_for(:question).first)
    expect { ask("x" * 501) }.not_to have_enqueued_job(AskJob)
    expect(AskQuestion.count).to eq(0)
  end

  it "answers 429 with a message and no row or job once over the limit" do
    allow(Ask::RateLimiter).to receive(:allow?).with("ask:user:#{organizer.id}").and_return(false)
    expect { ask("Hi") }.not_to have_enqueued_job(AskJob)
    expect(response).to have_http_status(:too_many_requests)
    expect(response.body).to include(I18n.t("asks.rate_limited"))
    expect(AskQuestion.count).to eq(0)
  end

  it "rate-limits per user across requests" do
    20.times { ask("Hi") }
    expect { ask("one more") }.not_to have_enqueued_job(AskJob)
    expect(response).to have_http_status(:too_many_requests)
  end

  it "is a 404 when Ask is not configured" do
    allow(Ask).to receive(:enabled?).and_return(false)
    expect { ask("Hi") }.not_to have_enqueued_job(AskJob)
    expect(response).to have_http_status(:not_found)
  end

  it "is a 404 for a non-member and for a wedding that does not exist" do
    expect { ask("Hi", as: create(:user)) }.not_to have_enqueued_job(AskJob)
    expect(response).to have_http_status(:not_found)
    ask("Hi", wedding: create(:wedding))
    expect(response).to have_http_status(:not_found)
  end

  it "requires sign-in" do
    post wedding_asks_path(wedding), params: { ask_question: { question: "Hi" } }
    expect(response).to redirect_to(new_session_path)
  end

  it "does not count an invalid question against the rate limit" do
    expect(Ask::RateLimiter).not_to receive(:allow?)
    ask("  ")
    ask("x" * 501)
  end

  describe "the status endpoint" do
    def status(question, as: organizer)
      sign_in(as)
      get wedding_ask_path(wedding, question)
    end

    it "returns the final partial for an answered question" do
      question = create(:ask_question, wedding:, user: organizer, question: "Q1", answer: "The answer", status: "answered")
      status(question)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("The answer", %(id="#{ActionView::RecordIdentifier.dom_id(question)}"))
      expect(response.body).not_to include("ask-poll")
    end

    it "answers 202 while the question is still pending" do
      status(create(:ask_question, wedding:, user: organizer))
      expect(response).to have_http_status(:accepted)
    end

    it "is never cached, whether pending or finished" do
      status(create(:ask_question, wedding:, user: organizer))
      expect(response.headers["Cache-Control"]).to include("no-store")
      status(create(:ask_question, wedding:, user: organizer, answer: "x", status: "answered"))
      expect(response.headers["Cache-Control"]).to include("no-store")
    end

    it "treats a stale pending question as failed" do
      question = create(:ask_question, wedding:, user: organizer, created_at: 4.minutes.ago)
      status(question)
      expect(response.body).to include(I18n.t("ask.fallback.stale"))
      expect(question.reload.status).to eq("failed")
    end

    it "is a 404 for another user's question or another wedding's" do
      theirs = create(:ask_question, wedding:, user: owner, answer: "x", status: "answered")
      status(theirs)
      expect(response).to have_http_status(:not_found)
      status(create(:ask_question, wedding: create(:wedding), user: organizer))
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "pending questions in the box" do
    it "poll for their status and subscribe to their stream" do
      pending = create(:ask_question, wedding:, user: organizer)
      sign_in(organizer)
      get wedding_dashboard_path(wedding)
      expect(response.body).to include('data-controller="ask-poll"', %(data-ask-poll-url-value="#{wedding_ask_path(wedding, pending)}"), "turbo-cable-stream-source")
    end

    it "show a stale pending question as failed and no longer subscribe" do
      create(:ask_question, wedding:, user: organizer, created_at: 4.minutes.ago)
      sign_in(organizer)
      get wedding_dashboard_path(wedding)
      expect(response.body).to include(I18n.t("ask.fallback.stale"))
      expect(response.body).not_to include("turbo-cable-stream-source", "ask-poll")
    end
  end

  describe "the box" do
    it "shows on organizer pages with only this user's last 5 questions in this wedding" do
      6.times { |i| create(:ask_question, wedding:, user: organizer, question: "Mine #{i}", answer: "Answer #{i}", status: "answered") }
      create(:ask_question, wedding:, user: owner, question: "Owner secret", answer: "x", status: "answered")
      create(:ask_question, wedding: create(:wedding), user: organizer, question: "Other wedding", answer: "x", status: "answered")
      sign_in(organizer)
      get wedding_dashboard_path(wedding)
      expect(response.body).to include("Mine 5", "Answer 5", "Mine 1")
      expect(response.body).not_to include("Mine 0", "Owner secret", "Other wedding")
      expect(response.body).to include(%(action="#{wedding_asks_path(wedding)}"))
    end

    it "is hidden without an API key" do
      allow(Ask).to receive(:enabled?).and_return(false)
      sign_in(organizer)
      get wedding_dashboard_path(wedding)
      expect(response.body).not_to include(wedding_asks_path(wedding))
    end
  end

  describe "the log" do
    let!(:mine) { create(:ask_question, wedding:, user: organizer, question: "Old one", answer: "A1", status: "answered", created_at: 2.days.ago) }
    let!(:newer) { create(:ask_question, wedding:, household: create(:household, wedding:, name: "Shah family"), question: "New one", answer: "A2", status: "refused") }
    let!(:elsewhere) { create(:ask_question, wedding: create(:wedding), user: owner, question: "Other wedding q", answer: "x", status: "answered") }

    it "lists the wedding's questions newest first for an owner" do
      sign_in(owner)
      get wedding_asks_path(wedding)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Old one", "New one", "A1", "Shah family")
      expect(response.body.index("New one")).to be < response.body.index("Old one")
      expect(response.body).not_to include("Other wedding q")
    end

    it "is forbidden to an organizer" do
      sign_in(organizer)
      get wedding_asks_path(wedding)
      expect(response).to have_http_status(:forbidden)
    end

    it "is a 404 to a non-member" do
      sign_in(create(:user))
      get wedding_asks_path(wedding)
      expect(response).to have_http_status(:not_found)
    end

    it "is a 404 when Ask is not configured" do
      allow(Ask).to receive(:enabled?).and_return(false)
      sign_in(owner)
      get wedding_asks_path(wedding)
      expect(response).to have_http_status(:not_found)
    end
  end
end

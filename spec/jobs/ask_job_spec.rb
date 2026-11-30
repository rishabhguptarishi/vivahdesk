require "rails_helper"

RSpec.describe AskJob do
  let(:wedding) { create(:wedding) }
  let(:user) { create(:user) }
  let!(:membership) { create(:membership, user:, wedding:, role: "organizer") }
  let(:question) { create(:ask_question, wedding:, user:, question: "Who is coming?") }
  include ActionCable::TestHelper
  include ActiveSupport::Testing::Assertions

  it "runs on its own ask queue" do
    expect(described_class.new.queue_name).to eq("ask")
    expect { described_class.perform_later(question.id, "en") }.to have_enqueued_job(described_class).on_queue("ask")
  end

  it "has a dedicated two-thread worker that the default worker does not share" do
    workers = YAML.safe_load(ERB.new(Rails.root.join("config/queue.yml").read).result, aliases: true).fetch("production").fetch("workers")
    ask = workers.select { |w| w["queues"].to_s.split(",").map(&:strip) == [ "ask" ] }
    expect(ask.sole["threads"]).to eq(2)
    others = workers - ask
    expect(others.map { |w| w["queues"].to_s }).to all(satisfy { |q| q != "*" && !q.split(",").map(&:strip).include?("ask") })
  end

  def run_with(client, locale: "en")
    allow(Ask).to receive(:client).and_return(client)
    described_class.perform_now(question.id, locale)
  end

  it "runs the engine and broadcasts the answer to the question's own stream" do
    expect { run_with(fake_client(final_message("Raj is coming."))) }.to have_broadcasted_to(question.to_gid_param)
    expect(question.reload).to have_attributes(status: "answered", answer: "Raj is coming.")
  end

  it "puts the answer in a replace of the question's element" do
    messages = capture_broadcasts(question.to_gid_param) { run_with(fake_client(final_message("Raj is coming."))) }
    expect(messages.sole).to include(%(action="replace"), %(target="#{ActionView::RecordIdentifier.dom_id(question)}"), "Raj is coming.")
  end

  it "broadcasts the refusal fallback in the asker's language" do
    messages = capture_broadcasts(question.to_gid_param) do
      run_with(fake_client(fake_message(:refusal, [ text_block("") ])), locale: "hi")
    end
    expect(question.reload.status).to eq("refused")
    expect(messages.sole).to include(I18n.t("ask.fallback.refused", locale: :hi))
  end

  it "broadcasts a generic failure and marks the row failed when the engine raises" do
    client = fake_client
    allow(client).to receive(:create).and_raise(RuntimeError, "secret internals")
    messages = capture_broadcasts(question.to_gid_param) { run_with(client) }
    expect(question.reload.status).to eq("failed")
    expect(messages.sole).to include(I18n.t("ask.fallback.failed"))
    expect(messages.sole).not_to include("secret internals")
  end

  it "broadcasts the failure text when the API fails" do
    client = fake_client
    allow(client).to receive(:create).and_raise(Anthropic::Errors::APIConnectionError.new(url: URI("https://x.test"), message: "boom"))
    messages = capture_broadcasts(question.to_gid_param) { run_with(client) }
    expect(question.reload.status).to eq("failed")
    expect(messages.sole).to include(I18n.t("ask.fallback.failed"))
  end

  it "fails cleanly when the asker is no longer a member" do
    membership.destroy!
    messages = capture_broadcasts(question.to_gid_param) { run_with(fake_client(final_message("x"))) }
    expect(question.reload.status).to eq("failed")
    expect(messages.sole).to include(I18n.t("ask.fallback.failed"))
  end

  it "runs a guest question through the household's tools" do
    household = create(:household, wedding:)
    guest_question = create(:ask_question, wedding:, household:, user: nil, question: "When?")
    allow(Ask).to receive(:client).and_return(fake_client(final_message("Soon.")))
    described_class.perform_now(guest_question.id, "en")
    expect(guest_question.reload).to have_attributes(status: "answered", answer: "Soon.")
  end

  it "saves and broadcasts the real answer when the row was expired while the engine was working" do
    question.update_columns(created_at: 4.minutes.ago) # rubocop:disable Rails/SkipsModelValidations
    client = fake_client(final_message("Raj is coming."))
    expired_status = nil
    allow(client).to receive(:create).and_wrap_original do |original, *args, **kwargs|
      expired_status = AskQuestion.find(question.id).expire_if_stale!.status
      original.call(*args, **kwargs)
    end

    messages = capture_broadcasts(question.to_gid_param) { run_with(client) }

    expect(expired_status).to eq("failed") # the row really was expired mid-run
    expect(question.reload).to have_attributes(status: "answered", answer: "Raj is coming.")
    expect(messages.sole).to include("Raj is coming.")
    expect(messages.sole).not_to include(I18n.t("ask.fallback.stale"))
  end

  it "does nothing for a question that is gone or already finished" do
    done = create(:ask_question, wedding:, user:, status: "answered", answer: "Done")
    expect { described_class.perform_now(done.id, "en") }.not_to have_broadcasted_to(done.to_gid_param)
    expect { described_class.perform_now(0, "en") }.not_to raise_error
  end
end

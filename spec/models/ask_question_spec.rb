require "rails_helper"

RSpec.describe AskQuestion do
  let(:wedding) { create(:wedding) }
  let(:user) { create(:user) }
  let(:household) { create(:household, wedding:) }

  it "is valid with a user as the asker, or a household, with defaults" do
    organizer = described_class.create!(wedding:, user:, question: "Who is coming?")
    guest = described_class.create!(wedding:, household:, question: "When is the haldi?")
    expect(organizer).to have_attributes(status: "pending", tools_used: [], input_tokens: 0, output_tokens: 0, asker_type: "organizer")
    expect(guest.asker_type).to eq("guest")
  end

  it "needs exactly one asker" do
    both = described_class.new(wedding:, user:, household:, question: "q")
    neither = described_class.new(wedding:, question: "q")
    expect([ both, neither ].map(&:valid?)).to eq([ false, false ])
    expect(both.errors[:base]).to eq([ "must be asked by one organizer or one household" ])
  end

  it "limits the question to 500 characters and requires it" do
    expect(described_class.new(wedding:, user:, question: "a" * 501)).not_to be_valid
    expect(described_class.new(wedding:, user:, question: "a" * 500)).to be_valid
    expect(described_class.new(wedding:, user:, question: " ")).not_to be_valid
  end

  it "rejects an unknown status" do
    expect(described_class.new(wedding:, user:, question: "q", status: "nope")).not_to be_valid
  end

  it "keeps the log when its user is deleted" do
    question = described_class.create!(wedding:, user:, question: "q")
    user.destroy!
    expect(question.reload.user_id).to be_nil
  end

  describe "#expire_if_stale!" do
    it "fails a pending question older than the window and leaves fresh ones alone" do
      old = described_class.create!(wedding:, user:, question: "q", created_at: 4.minutes.ago)
      fresh = described_class.create!(wedding:, user:, question: "q")
      old.expire_if_stale!
      fresh.expire_if_stale!
      expect(old).to have_attributes(status: "failed", answer: I18n.t("ask.fallback.stale"))
      expect(fresh.status).to eq("pending")
    end

    it "does not overwrite an answer that landed after this copy was loaded" do
      question = described_class.create!(wedding:, user:, question: "q", created_at: 4.minutes.ago)
      loaded = described_class.find(question.id)
      described_class.where(id: question.id).update_all(status: "answered", answer: "Real answer") # rubocop:disable Rails/SkipsModelValidations

      loaded.expire_if_stale!

      expect(question.reload).to have_attributes(status: "answered", answer: "Real answer")
      expect(loaded).to have_attributes(status: "answered", answer: "Real answer")
    end

    it "issues one conditional update" do
      question = described_class.create!(wedding:, user:, question: "q", created_at: 4.minutes.ago)
      sql = []
      callback = ->(*, payload) { sql << payload[:sql] if payload[:sql].start_with?("UPDATE") }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { question.expire_if_stale! }
      expect(sql.sole).to match(/WHERE .*"status" = 'pending'|"status" = \$\d/)
    end
  end

  it "backs off yet is polled for longer than the stale window" do
    js = Rails.root.join("app/javascript/controllers/ask_poll_controller.js").read
    const = ->(name) { js[/#{name} = (\d+)/, 1].to_i }
    max, fast, medium = const.("MAX_TRIES"), const.("FAST_TRIES"), const.("MEDIUM_TRIES")
    fast_ms, medium_ms, slow_ms = const.("FAST_INTERVAL"), const.("MEDIUM_INTERVAL"), const.("SLOW_INTERVAL")

    expect([ fast, fast_ms, medium_ms, slow_ms ]).to eq([ 5, 3000, 6000, 10_000 ])
    total_ms = fast * fast_ms + (medium - fast) * medium_ms + (max - medium) * slow_ms
    expect(total_ms / 1000.0).to be >= 3.5 * 60
    expect(total_ms / 1000.0).to be > described_class::STALE_AFTER.to_i
    expect(const.("RATE_LIMITED_WAIT")).to eq(30_000)
    expect(js).to include("response.status === 429")
  end
end

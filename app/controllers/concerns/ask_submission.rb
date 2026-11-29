# Shared by the organizer and guest Ask controllers: rate limit first, then save
# the pending question, then hand it to AskJob. The answer arrives over the
# question's own Turbo stream (see AskJob).
module AskSubmission
  extend ActiveSupport::Concern

  private

  def require_ask_enabled
    head :not_found unless Ask.enabled?
  end

  def submit_ask(engine, rate_key:, fallback_url:)
    text = params.expect(ask_question: [ :question ])[:question]
    # Only valid questions count against the limit; the limit comes before anything is saved.
    probe = AskQuestion.new(question: text.to_s.strip).tap(&:valid?)
    return ask_failed(:unprocessable_content, probe.errors.full_messages_for(:question).to_sentence, fallback_url) if probe.errors[:question].any?
    return ask_failed(:too_many_requests, t("asks.rate_limited"), fallback_url) unless Ask::RateLimiter.allow?(rate_key)

    @ask_question = engine.build(text)
    return ask_failed(:unprocessable_content, @ask_question.errors.full_messages.to_sentence, fallback_url) unless @ask_question.persisted?

    AskJob.perform_later(@ask_question.id, I18n.locale.to_s)
    respond_to do |format|
      format.turbo_stream { render "asks/create" }
      format.html { redirect_to fallback_url, notice: t("asks.sent"), status: :see_other }
    end
  end

  # Polled by pending questions: 202 while still waiting, the final partial once done.
  # Never cached: a stored "pending" must not outlive the answer.
  def render_ask_status(ask_question)
    response.headers["Cache-Control"] = "no-store"
    ask_question.expire_if_stale!
    return head(:accepted) if ask_question.pending?

    render partial: "asks/question", locals: { ask_question: }
  end

  def ask_failed(status, message, fallback_url)
    @ask_error = message
    respond_to do |format|
      format.turbo_stream { render "asks/error", status: }
      format.html { redirect_to fallback_url, alert: message, status: :see_other }
    end
  end
end

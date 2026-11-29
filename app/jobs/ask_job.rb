# Answers one saved, pending AskQuestion and pushes the result to the page that
# asked, over the question's own Turbo stream. Whatever happens, the asker gets
# something back: the answer, the refusal text, or a generic failure message.
# Nothing raw (no exception text) is ever broadcast.
class AskJob < ApplicationJob
  queue_as :default

  def perform(ask_question_id, locale)
    question = AskQuestion.pending.find_by(id: ask_question_id) or return
    locale = I18n.available_locales.map(&:to_s).include?(locale.to_s) ? locale.to_s : I18n.default_locale.to_s

    I18n.with_locale(locale) do
      run(question, locale)
      broadcast(question.reload)
    end
  end

  private

  def run(question, locale)
    asker = question.household ? { household: question.household } : { user: question.user }
    Ask::Engine.new(wedding: question.wedding, **asker).run(question, locale:)
  rescue StandardError => e
    Rails.logger.error("AskJob: #{e.class} for question #{question.id}")
    question.update_columns(status: "failed", answer: I18n.t("ask.fallback.failed")) # rubocop:disable Rails/SkipsModelValidations
  end

  def broadcast(question)
    Turbo::StreamsChannel.broadcast_replace_to(question, target: ActionView::RecordIdentifier.dom_id(question),
                                                         partial: "asks/question", locals: { ask_question: question })
  end
end

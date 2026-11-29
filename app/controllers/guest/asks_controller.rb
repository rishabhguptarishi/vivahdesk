# Ask on the guest page. Same link lookup, private headers, locale and
# throttling as the page itself; the engine only ever sees this household.
class Guest::AsksController < Guest::RsvpsController
  include AskSubmission

  before_action :require_ask_enabled

  def show
    render_ask_status(@household.ask_questions.find(params[:id]))
  end

  def create
    engine = Ask::Engine.new(wedding: @household.wedding, household: @household)
    submit_ask(engine, rate_key: "ask:household:#{@household.id}", fallback_url: guest_rsvp_path(token: @household.token, locale: chosen_locale))
  end
end

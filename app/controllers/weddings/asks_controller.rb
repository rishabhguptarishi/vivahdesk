# Ask for organizers and owners. Asking is open to every member; the log of
# everything asked is for owners only.
class Weddings::AsksController < ApplicationController
  include WeddingScoped
  include AskSubmission

  before_action :require_ask_enabled
  before_action :require_owner!, only: :index

  def index
    @wedding = Current.wedding
    @ask_questions = Current.wedding.ask_questions.includes(:user, :household).recent.limit(200)
  end

  def show
    render_ask_status(AskQuestion.where(wedding: Current.wedding, user: Current.user).find(params[:id]))
  end

  def create
    engine = Ask::Engine.new(wedding: Current.wedding, user: Current.user)
    submit_ask(engine, rate_key: "ask:user:#{Current.user.id}", fallback_url: wedding_path(Current.wedding))
  end
end

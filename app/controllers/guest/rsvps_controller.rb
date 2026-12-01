# The family page: reply form, reminders, Ask. Only with a guest session; the
# family is the one the session belongs to.
class Guest::RsvpsController < ApplicationController
  include GuestAuthentication
  include ResponseParams

  before_action :require_guest_session
  before_action :load_household

  def show
    @summary = params[:done].present?
    render_page
  end

  def update
    submitted = response_params
    result = Households::SubmitResponse.call(household: @household, params: submitted, actor: current_guest_session)
    return render_page(status: :forbidden) if result.closed?

    unless result.ok?
      flash.now[:alert] = result.errors.to_sentence
      return render_page(status: :unprocessable_content, submitted:)
    end

    redirect_to guest_rsvp_path(invite_token: @wedding.invite_token, done: 1, locale: chosen_locale), status: :see_other
  end

  private

  def load_household
    @household = current_guest_session.household
    @own_phone = current_guest_session.phone
  end

  def render_page(status: :ok, submitted: nil)
    @events = @wedding.events.where(visible_to_guests: true).merge(Event.ordered).includes(:menu_items).to_a
    @open = @wedding.rsvp_open?
    load_response_form(submitted:)
    render :show, status:
  end
end

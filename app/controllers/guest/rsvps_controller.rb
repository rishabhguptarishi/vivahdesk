class Guest::RsvpsController < ApplicationController
  allow_unauthenticated_access
  prepend_before_action :load_household
  layout "guest"

  def show
    @summary = params[:done].present?
    render_page
  end

  def update
    result = Guests::SubmitRsvp.call(household: @household, answers: answers_param, new_guests: new_guests_param)
    return render_page(status: :forbidden) if result.closed?

    flash[:alert] = result.errors.to_sentence if result.errors.any?
    redirect_to guest_rsvp_path(token: @household.token, done: 1), status: :see_other
  end

  private

  def load_household
    @household = Household.kept.joins(:wedding).merge(Wedding.kept).find_by(token: params[:token])
    render "guest/rsvps/not_found", status: :not_found, layout: "guest" if @household.nil?
  end

  # Household locale unless the link asks for another one.
  def set_locale(&action)
    locale = requested_locale || available_locale(@household&.locale) || I18n.default_locale
    I18n.with_locale(locale, &action)
  end

  def answers_param = params.fetch(:answers, {}).then { |value| value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : {} }

  def new_guests_param
    value = params[:new_guests]
    value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h.values : []
  end

  def render_page(status: :ok)
    @wedding = @household.wedding
    @events = @household.events.where(visible_to_guests: true).merge(Event.ordered).to_a
    @guests = @household.guests.order(:id).to_a
    @rsvps = Rsvp.where(guest_id: @guests.map(&:id)).index_by { |rsvp| [ rsvp.guest_id, rsvp.event_id ] }
    @open = @wedding.rsvp_open?
    @new_rows = @open && @guests.any? && @events.any? ? @household.open_seats : 0
    render :show, status:
  end
end

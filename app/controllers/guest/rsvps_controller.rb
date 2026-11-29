class Guest::RsvpsController < ApplicationController
  allow_unauthenticated_access
  prepend_before_action :load_household
  prepend_before_action :set_private_headers
  layout "guest"
  helper_method :chosen_locale

  def show
    @summary = params[:done].present?
    render_page
  end

  def update
    result = Guests::SubmitRsvp.call(household: @household, answers: answers_param, new_guests: new_guests_param)
    return render_page(status: :forbidden) if result.closed?

    unless result.ok?
      flash.now[:alert] = result.errors.to_sentence
      return render_page(status: :unprocessable_content)
    end

    flash[:alert] = result.errors.to_sentence if result.errors.any?
    redirect_to guest_rsvp_path(token: @household.token, done: 1, locale: chosen_locale), status: :see_other
  end

  private

  # Search engines and referrers must never see a household link.
  def set_private_headers
    response.headers["X-Robots-Tag"] = "noindex, nofollow"
    response.headers["Referrer-Policy"] = "no-referrer"
  end

  # Unknown, regenerated, discarded and deleted-wedding links all render the
  # same page. It runs before set_locale, so it picks the locale itself.
  def load_household
    @household = Household.kept.joins(:wedding).merge(Wedding.kept).find_by(token: params[:token])
    return if @household

    I18n.with_locale(requested_locale || I18n.default_locale) do
      render "guest/rsvps/invalid", status: :not_found, layout: "guest"
    end
  end

  # Household locale unless the link asks for another one.
  def set_locale(&action)
    locale = requested_locale || available_locale(@household&.locale) || I18n.default_locale
    I18n.with_locale(locale, &action)
  end

  # The language picked with the toggle, so saving does not fall back to the
  # household's; nil (omitted from urls) when the link had no ?locale=.
  def chosen_locale = (I18n.locale if params[:locale].present?)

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

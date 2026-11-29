class Guest::RsvpsController < ApplicationController
  include ResponseParams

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
    submitted = response_params
    result = Households::SubmitResponse.call(household: @household, params: submitted)
    return render_page(status: :forbidden) if result.closed?

    unless result.ok?
      flash.now[:alert] = result.errors.to_sentence
      return render_page(status: :unprocessable_content, submitted:)
    end

    redirect_to guest_rsvp_path(token: @household.token, done: 1, locale: chosen_locale), status: :see_other
  end

  # One .ics with every visible event; the same lookup and protections as the page.
  def calendar
    events = @household.wedding.events.where(visible_to_guests: true).merge(Event.ordered).includes(:wedding).to_a
    response.headers["Content-Disposition"] = %(attachment; filename="#{@household.wedding.slug}.ics")
    render plain: Calendar::Ics.for(@household.wedding, events), content_type: "text/calendar"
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

  def render_page(status: :ok, submitted: nil)
    @wedding = @household.wedding
    @events = @wedding.events.where(visible_to_guests: true).merge(Event.ordered).includes(:menu_items).to_a
    @open = @wedding.rsvp_open?
    load_response_form(submitted:)
    render :show, status:
  end
end

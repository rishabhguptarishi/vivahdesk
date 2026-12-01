class Guest::InvitesController < ApplicationController
  include GuestAuthentication

  def show
    @events = visible_events.includes(:menu_items).to_a
  end

  # One .ics with every visible event.
  def calendar
    events = visible_events.includes(:wedding).to_a
    response.headers["Content-Disposition"] = %(attachment; filename="#{@wedding.slug}.ics")
    render plain: Calendar::Ics.for(@wedding, events), content_type: "text/calendar"
  end

  private

  def visible_events = @wedding.events.where(visible_to_guests: true).merge(Event.ordered)
end

module TravelHelper
  def transport_mode_options
    [ [ t("guest.rsvps.travel_fields.modes.own_car"), "own_car" ], [ t("guest.rsvps.travel_fields.modes.train"), "train" ],
      [ t("guest.rsvps.travel_fields.modes.flight"), "flight" ], [ t("guest.rsvps.travel_fields.modes.bus"), "bus" ],
      [ t("guest.rsvps.travel_fields.modes.other"), "other" ] ]
  end

  # One line describing a travel plan, e.g. "Arrives Wed, 10 February 2027, 14:30 · Train · 12951".
  def travel_line(plan)
    [ (t("guest.rsvps.travel_line.arrives", when: travel_moment(plan.arrival_on, plan.arrival_time)) if plan.arrival_on),
      (t("guest.rsvps.travel_line.leaves", when: travel_moment(plan.departure_on, plan.departure_time)) if plan.departure_on),
      transport_mode_options.rassoc(plan.transport_mode)&.first,
      plan.transport_number.presence,
      plan.station.presence,
      (t("guest.rsvps.travel_line.needs_parking") if plan.needs_parking) ].compact_blank.join(" · ")
  end

  private

  def travel_moment(date, time) = [ l(date, format: :long), time&.strftime("%H:%M") ].compact.join(", ")
end

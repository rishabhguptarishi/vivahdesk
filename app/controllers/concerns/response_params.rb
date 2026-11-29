# The params of the family response form, shared by the guest page and the
# organizer entry. Only these keys reach Households::SubmitResponse, which
# decides everything else (added_by_guest, reviewed_at, who is main contact).
module ResponseParams
  extend ActiveSupport::Concern

  TRAVEL_KEYS = %i[arrival_on arrival_time departure_on departure_time transport_mode transport_number station needs_parking].freeze
  MEMBER_KEYS = [ :id, :name, :age_group, :relation, :phone, :_destroy, :travels_separately, { travel: TRAVEL_KEYS } ].freeze

  private

  def response_params
    params.slice(:response, :dietary_note, :whatsapp_reminders, :main_contact_id, :travel, :members)
          .permit(:response, :dietary_note, :whatsapp_reminders, :main_contact_id, travel: TRAVEL_KEYS, members: MEMBER_KEYS).to_h
  end

  # What the form needs to draw itself. After a failed submit, pass the
  # submitted params and the form shows what was typed (changed members, new
  # rows, travel) instead of the saved state; nothing here is saved.
  def load_response_form(submitted: nil)
    @members = @household.guests.includes(:travel_plan).order(:id).to_a
    @family_plan = @household.family_travel_plan || TravelPlan.new
    overlay_submitted(submitted) if submitted
  end

  def overlay_submitted(submitted)
    @household.response = submitted["response"] if Household::RESPONSES.include?(submitted["response"])
    @household.dietary_note = submitted["dietary_note"] if submitted.key?("dietary_note")
    @household.whatsapp_reminders = ActiveModel::Type::Boolean.new.cast(submitted["whatsapp_reminders"]) || false if submitted.key?("whatsapp_reminders")
    @family_plan.assign_attributes(submitted_travel(submitted["travel"])) if submitted["travel"].is_a?(Hash)
    @main_contact_id = submitted["main_contact_id"].presence&.to_i

    rows = submitted["members"]
    rows = rows.values if rows.is_a?(Hash)
    by_id = @members.index_by { |member| member.id.to_s }
    Array(rows).grep(Hash).each do |row|
      member = by_id[row["id"].to_s] if row["id"].present?
      member ||= Guest.new.tap { |guest| @members << guest } if row["id"].blank? && row["name"].present?
      next unless member

      member.assign_attributes(row.slice(*Households::SubmitResponse::MEMBER_FIELDS))
      member.mark_for_destruction if member.persisted? && ActiveModel::Type::Boolean.new.cast(row["_destroy"])
      overlay_member_travel(member, row)
    end
  end

  # The member's plan as typed, set in memory only; the saved plan stays in the database.
  def overlay_member_travel(member, row)
    case row["travels_separately"].to_s
    when "1", "true" then member.association(:travel_plan).target = TravelPlan.new(submitted_travel(row["travel"]))
    when "0", "false" then member.association(:travel_plan).target = nil
    end
  end

  def submitted_travel(raw)
    return {} unless raw.is_a?(Hash)

    attrs = raw.slice(*Households::SubmitResponse::TRAVEL_FIELDS).transform_values { |value| value.is_a?(String) ? value.strip.presence : value }
    attrs["needs_parking"] = ActiveModel::Type::Boolean.new.cast(attrs["needs_parking"]) || false if attrs.key?("needs_parking")
    attrs
  end
end

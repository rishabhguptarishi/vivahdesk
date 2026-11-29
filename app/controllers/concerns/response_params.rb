# The params of the family response form, shared by the guest page and the
# organizer entry. Only these keys reach Households::SubmitResponse, which
# decides everything else (added_by_guest, reviewed_at, who is main contact).
module ResponseParams
  extend ActiveSupport::Concern

  TRAVEL_KEYS = %i[arrival_on arrival_time departure_on departure_time transport_mode transport_number station needs_parking].freeze
  MEMBER_KEYS = [ :id, :name, :age_group, :relation, :phone, :_destroy, :travels_separately, { travel: TRAVEL_KEYS } ].freeze

  private

  def response_params
    params.permit(:response, :dietary_note, :whatsapp_reminders, :main_contact_id, travel: TRAVEL_KEYS, members: MEMBER_KEYS).to_h
  end

  # What the form needs to draw itself from the household's saved state.
  def load_response_form
    @members = @household.guests.includes(:travel_plan).order(:id).to_a
    @family_plan = @household.family_travel_plan || TravelPlan.new
  end
end

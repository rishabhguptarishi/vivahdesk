# A verified number asks the hosts to add it to a family, or to let them join.
class Guest::RequestsController < ApplicationController
  include GuestAuthentication
  include GuestVerified

  before_action :require_verified_phone

  def create
    return render_waiting if pending_request

    kind = GuestRequest::KINDS.include?(params[:kind].to_s) ? params[:kind].to_s : "join"
    household = @wedding.households.kept.find_by(id: params[:household_id]) if kind == "number_change"
    request = GuestRequest.new(wedding: @wedding, kind:, household:, phone: verified_phone,
                               name: params[:name].to_s.squish, note: params[:note].to_s.strip.presence)
    if request.save
      render_waiting
    else
      # No family search here: only the rate-limited lookup may search.
      @declined = declined?
      flash.now[:alert] = request.errors.full_messages.to_sentence
      render "guest/lookups/show", status: :unprocessable_content
    end
  rescue ActiveRecord::RecordNotUnique
    @pending_request = nil
    render_waiting
  end
end

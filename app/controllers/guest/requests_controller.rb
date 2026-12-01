# A verified number asks the hosts to add it to a family, or to let them join.
class Guest::RequestsController < ApplicationController
  include GuestAuthentication
  include GuestVerified

  before_action :require_verified_phone

  def create
    return redirect_to_waiting if pending_request

    kind = GuestRequest::KINDS.include?(params[:kind].to_s) ? params[:kind].to_s : "join"
    household = @wedding.households.kept.find_by(id: params[:household_id]) if kind == "number_change"
    request = GuestRequest.new(wedding: @wedding, kind:, household:, phone: verified_phone,
                               name: params[:name].to_s.squish, note: params[:note].to_s.strip.presence)
    if request.save
      redirect_to_waiting
    else
      # No family search here: only the rate-limited lookup may search.
      @declined = declined?
      flash.now[:alert] = request.errors.full_messages.to_sentence
      render "guest/lookups/show", status: :unprocessable_content
    end
  rescue ActiveRecord::RecordNotUnique
    @pending_request = nil
    redirect_to_waiting
  end

  private

  # The lookup page shows the waiting page while a request is pending. Turbo needs a redirect after a form post.
  def redirect_to_waiting
    redirect_to guest_lookup_path(invite_token: @wedding.invite_token, locale: chosen_locale), status: :see_other
  end
end

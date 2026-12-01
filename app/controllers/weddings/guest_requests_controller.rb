class Weddings::GuestRequestsController < ApplicationController
  include WeddingScoped
  before_action :set_request, only: %i[approve decline]

  def index
    requests = Current.wedding.guest_requests
    @pending = requests.pending.recent.includes(household: :guests)
    @decided = requests.where.not(status: "pending").recent.includes(:household, :decided_by).limit(20)
    @households = Current.wedding.households.kept.order(:name)
  end

  def approve
    guest = @request.approve!(by: Current.user, guest_id: params[:guest_id].presence, household_id: chosen_household_id)
    redirect_to wedding_guest_requests_path(Current.wedding), notice: t(".approved", name: guest.name), status: :see_other
  rescue GuestRequest::NotPending
    already_decided
  rescue GuestRequest::NotApprovable
    redirect_to wedding_guest_requests_path(Current.wedding), alert: t(".not_approvable"), status: :see_other
  rescue ActiveRecord::RecordNotFound
    redirect_to wedding_guest_requests_path(Current.wedding), alert: t(".not_found"), status: :see_other
  rescue ActiveRecord::RecordInvalid => e
    redirect_to wedding_guest_requests_path(Current.wedding), alert: t(".failed", reason: e.record.errors.full_messages.to_sentence), status: :see_other
  end

  def decline
    @request.decline!(by: Current.user)
    redirect_to wedding_guest_requests_path(Current.wedding), notice: t(".declined", name: @request.name), status: :see_other
  rescue GuestRequest::NotPending
    already_decided
  end

  private

  def set_request
    @request = Current.wedding.guest_requests.find(params[:id])
  end

  # "New family" ignores the picker; "existing family" needs a choice.
  def chosen_household_id
    return if params[:target] == "new"

    params[:household_id].presence || (params[:target] == "existing" ? raise(ActiveRecord::RecordNotFound) : nil)
  end

  def already_decided
    redirect_to wedding_guest_requests_path(Current.wedding), alert: t("weddings.guest_requests.already_decided"), status: :see_other
  end
end

# Find your family: for a number that proved itself by code but is on no family.
# Shows only family names and masked numbers.
class Guest::LookupsController < ApplicationController
  include GuestAuthentication
  include GuestVerified

  LIMIT_PER_HOUR = 5

  before_action :require_verified_phone

  def show
    render_start
  end

  def create
    return render_waiting if pending_request

    key = "guest_lookup:#{@wedding.id}:#{Digest::SHA256.hexdigest(verified_phone)}"
    if Rails.cache.increment(key, 1, expires_in: 1.hour).to_i > LIMIT_PER_HOUR
      flash.now[:alert] = t("guest.lookups.too_many")
      return render_start(status: :too_many_requests)
    end

    @name = params[:name].to_s.squish
    @matches = Guests::FamilyLookup.call(wedding: @wedding, name: @name)
    @declined = declined?
    render :results
  end

  private

  def render_start(status: :ok)
    return render_waiting if pending_request

    @declined = declined?
    render :show, status:
  end
end

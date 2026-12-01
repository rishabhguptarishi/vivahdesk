# For guest pages that need a code-verified number (see GuestAuthentication).
module GuestVerified
  extend ActiveSupport::Concern

  private

  def require_verified_phone
    return if verified_phone

    redirect_to new_guest_login_path(invite_token: @wedding.invite_token, locale: chosen_locale), notice: t("guest.logins.please_log_in")
  end

  def pending_request
    @pending_request ||= GuestRequest.pending.find_by(wedding: @wedding, phone: verified_phone)
  end

  # The latest request is declined and nothing is newer.
  def declined? = GuestRequest.latest_for(wedding: @wedding, phone: verified_phone)&.declined? || false

  def render_waiting
    render "guest/requests/waiting"
  end
end

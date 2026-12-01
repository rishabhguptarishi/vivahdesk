# Shared by every guest-facing controller under /w/:invite_token: no staff
# login, private headers, the wedding looked up from the invite link, and the
# page language.
module GuestAuthentication
  extend ActiveSupport::Concern

  included do
    allow_unauthenticated_access
    # Prepended last runs first: headers must be set even when the lookup 404s.
    prepend_before_action :load_wedding
    prepend_before_action :set_private_headers
    # These pages send Referrer-Policy: no-referrer, so browsers post native
    # forms with "Origin: null" and Rails' origin check would refuse every one.
    # The authenticity token is still required.
    self.forgery_protection_origin_check = false
    layout "guest"
    helper_method :chosen_locale
  end

  private

  # Search engines and referrers must never see an invite link.
  def set_private_headers
    response.headers["X-Robots-Tag"] = "noindex, nofollow"
    response.headers["Referrer-Policy"] = "no-referrer"
  end

  # Unknown and discarded-wedding links render the same page. It runs before
  # set_locale, so it picks the locale itself.
  def load_wedding
    @wedding = Wedding.kept.find_by(invite_token: params[:invite_token])
    return if @wedding

    I18n.with_locale(requested_locale || I18n.default_locale) do
      render "guest/invites/invalid", status: :not_found, layout: "guest"
    end
  end

  def guest_cookie_name = "vd_guest_#{@wedding.id}"
  def verified_cookie_name = "vd_verified_#{@wedding.id}"

  # The family session of this wedding, or nil. One that is no longer usable
  # (number removed, family discarded, expired) is deleted on the spot.
  def current_guest_session
    return @current_guest_session if defined?(@current_guest_session)

    @current_guest_session = begin
      record = GuestSession.find_by(id: cookies.signed[guest_cookie_name], wedding_id: @wedding.id) if cookies.signed[guest_cookie_name]
      if record&.usable?
        set_guest_cookie(record) if record.seen!
        record
      else
        record&.destroy
        cookies.delete(guest_cookie_name)
        nil
      end
    end
  end

  def start_guest_session(household, phone)
    current_guest_session&.destroy
    session = GuestSession.create!(wedding: @wedding, household:, phone:, user_agent: request.user_agent.to_s.first(255),
                                   ip_address: request.remote_ip, last_seen_at: Time.current)
    set_guest_cookie(session)
    @current_guest_session = session
  end

  # Rewritten whenever last use is renewed, so the cookie lasts 90 days from last use.
  def set_guest_cookie(session)
    cookies.signed[guest_cookie_name] = { value: session.id, httponly: true, same_site: :lax, expires: GuestSession::LIFETIME.from_now }
  end

  def require_guest_session
    return if current_guest_session

    redirect_to new_guest_login_path(invite_token: @wedding.invite_token, locale: chosen_locale), notice: t("guest.logins.please_log_in")
  end

  # A number that proved itself by code but is on no family (or on several):
  # remembered for a short while, only in an encrypted cookie.
  def verified_phone = cookies.encrypted[verified_cookie_name]

  def remember_verified_phone(phone)
    cookies.encrypted[verified_cookie_name] = { value: phone, httponly: true, same_site: :lax, expires: 30.minutes.from_now }
  end

  def forget_verified_phone = cookies.delete(verified_cookie_name)

  # ?locale=, then the logged-in family's language, then the wedding's default.
  def set_locale(&action)
    locale = requested_locale || available_locale(current_guest_session&.household&.locale) ||
             available_locale(@wedding&.default_locale) || I18n.default_locale
    I18n.with_locale(locale, &action)
  end

  # The language picked with the toggle, so a later redirect keeps it; nil
  # (omitted from urls) when the link had no ?locale=.
  def chosen_locale = (I18n.locale if params[:locale].present?)
end

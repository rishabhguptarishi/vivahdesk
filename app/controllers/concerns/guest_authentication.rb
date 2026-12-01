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

  # ?locale=, then the household's language once one is resolved, then the
  # wedding's default.
  def set_locale(&action)
    locale = requested_locale || available_locale(@household&.locale) || available_locale(@wedding&.default_locale) || I18n.default_locale
    I18n.with_locale(locale, &action)
  end

  # The language picked with the toggle, so a later redirect keeps it; nil
  # (omitted from urls) when the link had no ?locale=.
  def chosen_locale = (I18n.locale if params[:locale].present?)
end

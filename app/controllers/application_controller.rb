class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  around_action :set_locale

  private

  def set_locale(&action)
    I18n.with_locale(requested_locale || I18n.default_locale, &action)
  end

  def requested_locale
    locale = params[:locale].to_s.to_sym
    locale if I18n.available_locales.include?(locale)
  end
end

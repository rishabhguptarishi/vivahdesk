class ApplicationController < ActionController::Base
  include Authentication
  around_action :set_locale

  private

  def set_locale(&action)
    I18n.with_locale(requested_locale || user_locale || I18n.default_locale, &action)
  end

  def user_locale
    available_locale(Current.user&.locale)
  end

  def requested_locale
    available_locale(params[:locale])
  end

  def available_locale(value)
    locale = value.to_s.to_sym
    locale if I18n.available_locales.include?(locale)
  end
end

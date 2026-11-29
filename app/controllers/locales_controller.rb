# Saves the signed-in organizer's language (the switch in the page header).
class LocalesController < ApplicationController
  def update
    locale = available_locale(params[:locale])
    return head :unprocessable_content unless locale

    Current.user.update!(locale: locale.to_s)
    redirect_to return_path, status: :see_other
  end

  private

  # Back to the page the switch was on, without its ?locale= (which would win
  # over the language just saved). Same-host paths only.
  def return_path
    referer = URI.parse(request.referer.to_s)
    return root_path unless referer.host == request.host && referer.path.match?(%r{\A/(?![/\\])})

    query = Rack::Utils.parse_nested_query(referer.query).except("locale")
    query.empty? ? referer.path : "#{referer.path}?#{query.to_query}"
  rescue URI::InvalidURIError, Rack::QueryParser::ParameterTypeError, Rack::QueryParser::InvalidParameterError, ArgumentError
    root_path
  end
end

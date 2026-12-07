# The all / bride / groom / both filter shared by the vendor, budget and payment pages.
module SideFilter
  extend ActiveSupport::Concern

  included do
    helper_method :side_filter
  end

  private

  def side_filter
    params[:side].to_s.presence_in(Wedding::SIDES.map(&:to_s))
  end
end

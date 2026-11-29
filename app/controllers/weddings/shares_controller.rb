# Tracking and rotating a household's personal link. The link itself is sent by
# the organizer from their own WhatsApp (see WhatsappLink).
class Weddings::SharesController < ApplicationController
  include WeddingScoped
  before_action :set_household

  def mark_shared
    @household.update!(link_shared_at: Time.current)
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.replace(helpers.dom_id(@household), partial: "weddings/households/row",
                                                  locals: { household: @household })
      end
      format.html { redirect_to wedding_households_path(Current.wedding) }
    end
  end

  def regenerate_link
    @household.regenerate_token!(actor: Current.user)
    redirect_to wedding_households_path(Current.wedding), notice: t(".regenerated", name: @household.name)
  end

  private

  def set_household
    @household = Current.wedding.households.kept.find(params[:id])
  end
end

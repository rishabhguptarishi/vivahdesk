# Every organizer controller nested under a wedding includes this. The wedding is
# only ever found through the current user's memberships, so a wedding the user
# does not belong to is indistinguishable from one that does not exist (404).
module WeddingScoped
  extend ActiveSupport::Concern

  included do
    before_action :set_wedding
  end

  private

  def set_wedding
    Current.wedding = Current.user.weddings.kept.find(params[:wedding_id] || params[:id])
    Current.membership = Current.user.memberships.find_by!(wedding: Current.wedding)
  end

  def require_owner!
    head :forbidden unless Current.membership&.owner?
  end
end

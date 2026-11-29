class Weddings::MembersController < ApplicationController
  include WeddingScoped
  before_action :require_owner!, only: %i[update destroy]

  def index
    @memberships = Current.wedding.memberships.includes(:user).order(:created_at)
    @invites = Current.wedding.member_invites.pending.order(:expires_at) if Current.membership.owner?
  end

  def update
    role = params.expect(membership: [ :role ])[:role]
    return redirect_to(wedding_members_path(Current.wedding), alert: t(".invalid")) unless Membership::ROLES.include?(role)

    guarded_change { |membership| membership.update!(role: role) }
    redirect_to wedding_members_path(Current.wedding), flash_result(t(".updated"))
  end

  def destroy
    guarded_change { |membership| membership.destroy! }
    return redirect_to(weddings_path, notice: t(".removed")) if @membership.destroyed? && @membership.user_id == Current.user.id

    redirect_to wedding_members_path(Current.wedding), flash_result(t(".removed"))
  end

  private

  # Serialize on the wedding row so two owners cannot demote or remove each other
  # at the same time and leave the wedding without an owner.
  def guarded_change
    @blocked = false
    Current.wedding.with_lock do
      @membership = Current.wedding.memberships.find(params[:id])
      if @membership.last_owner? && (action_name == "destroy" || params.dig(:membership, :role) != "owner")
        @blocked = true
      else
        yield @membership
      end
    end
  end

  def flash_result(success)
    @blocked ? { alert: t("weddings.members.last_owner") } : { notice: success }
  end
end

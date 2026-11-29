class MemberInvitesController < ApplicationController
  before_action :set_invite

  # Confirmation only: accepting on GET would let email scanners and prefetching consume invites.
  def show
    @wedding = @invite.wedding
    reason = rejection_reason
    redirect_to after_rejection_path(reason), alert: t("member_invites.errors.#{reason}") if reason
  end

  def accept
    @invite.accept!(Current.user)
    redirect_to wedding_path(@invite.wedding), notice: t(".accepted", wedding: @invite.wedding.title)
  rescue MemberInvite::Invalid => e
    reason = e.class.name.demodulize.underscore
    redirect_to after_rejection_path(reason), alert: t("member_invites.errors.#{reason}")
  end

  private

  def set_invite
    @invite = MemberInvite.find_by_token(params[:token])
    redirect_to root_path, alert: t("member_invites.errors.not_found") unless @invite
  end

  def rejection_reason
    if @invite.accepted_at then "used"
    elsif @invite.expires_at <= Time.current then "expired"
    elsif Current.user.email != @invite.email then "wrong_email"
    elsif @invite.wedding.memberships.exists?(user: Current.user) then "already_member"
    end
  end

  def after_rejection_path(reason)
    reason.to_s == "already_member" ? wedding_path(@invite.wedding) : root_path
  end
end

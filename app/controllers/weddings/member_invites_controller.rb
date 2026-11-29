class Weddings::MemberInvitesController < ApplicationController
  include WeddingScoped
  before_action :require_owner!

  def create
    invite = Current.wedding.member_invites.new(invite_params.merge(invited_by: Current.user))
    if invite.save
      MemberInviteMailer.invitation(invite, invite.token).deliver_now
      redirect_to wedding_members_path(Current.wedding), notice: t(".sent", email: invite.email)
    else
      redirect_to wedding_members_path(Current.wedding), alert: t(".invalid")
    end
  end

  private

  def invite_params
    params.expect(member_invite: %i[email role])
  end
end

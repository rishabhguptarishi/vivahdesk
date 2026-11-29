class MemberInviteMailer < ApplicationMailer
  def invitation(invite, token)
    @wedding = invite.wedding
    @inviter = invite.invited_by.name.presence || invite.invited_by.email
    @role = t("weddings.roles.#{invite.role}")
    @url = member_invite_url(token)
    @days = (MemberInvite::LIFETIME / 1.day).to_i
    mail to: invite.email, subject: t(".subject", wedding: @wedding.title)
  end
end

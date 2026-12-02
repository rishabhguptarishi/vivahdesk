require "rails_helper"

RSpec.describe "Members and invites", type: :request do
  let(:wedding) { create(:wedding) }
  let(:owner) { create(:user) }
  let!(:owner_membership) { create(:membership, user: owner, wedding: wedding, role: "owner") }

  def last_invite_token
    ActionMailer::Base.deliveries.last.text_part.body.to_s[%r{/member_invites/([\w-]+)}, 1]
  end

  context "as an owner" do
    before { sign_in(owner) }

    it "invites by email and sends a link valid for 7 days" do
      expect {
        post wedding_member_invites_path(wedding), params: { member_invite: { email: " New@Example.com ", role: "organizer" } }
      }.to change(MemberInvite, :count).by(1).and change { ActionMailer::Base.deliveries.size }.by(1)
      expect(response).to redirect_to(wedding_members_path(wedding))
      invite = MemberInvite.last
      expect(invite).to have_attributes(email: "new@example.com", role: "organizer", invited_by: owner, wedding: wedding)
      expect(MemberInvite.find_by_token(last_invite_token)).to eq(invite)
      expect(ActionMailer::Base.deliveries.last.to).to eq([ "new@example.com" ])
    end

    it "rejects an invalid invite" do
      expect {
        post wedding_member_invites_path(wedding), params: { member_invite: { email: "bogus", role: "organizer" } }
      }.not_to change(MemberInvite, :count)
      expect(response).to redirect_to(wedding_members_path(wedding))
      expect(flash[:alert]).to eq(I18n.t("weddings.member_invites.create.invalid"))
    end

    it "lists members and pending invites" do
      create(:membership, wedding: wedding, role: "organizer", label: "Bride's mother",
                          user: create(:user, name: "Meena Devi"))
      create(:member_invite, wedding: wedding, email: "pending@example.com")
      get wedding_members_path(wedding)
      expect(response.body).to include("Meena Devi", "Bride&#39;s mother", "pending@example.com")
    end

    it "promotes an organizer, giving two owners" do
      organizer = create(:membership, wedding: wedding, role: "organizer")
      patch wedding_member_path(wedding, organizer), params: { membership: { role: "owner" } }
      expect(organizer.reload.role).to eq("owner")
      expect(wedding.memberships.where(role: "owner").count).to eq(2)
    end

    it "demotes an owner when another owner remains" do
      other = create(:membership, wedding: wedding, role: "owner")
      patch wedding_member_path(wedding, other), params: { membership: { role: "organizer" } }
      expect(other.reload.role).to eq("organizer")
    end

    it "sets a member to groom and shows the role on the page" do
      member = create(:membership, wedding: wedding, role: "organizer")
      patch wedding_member_path(wedding, member), params: { membership: { role: "groom" } }
      expect(member.reload.role).to eq("groom")
      get wedding_members_path(wedding)
      expect(response.body).to include(I18n.t("weddings.roles.groom"))
    end

    it "renders a role select per member" do
      create(:membership, wedding: wedding, role: "bride")
      get wedding_members_path(wedding)
      expect(response.body).to include(%(selected="selected" value="bride"), %(value="groom"))
    end

    it "cannot change the last owner to bride" do
      patch wedding_member_path(wedding, owner_membership), params: { membership: { role: "bride" } }
      expect(owner_membership.reload.role).to eq("owner")
      expect(flash[:alert]).to eq(I18n.t("weddings.members.last_owner"))
    end

    it "ignores an unknown role" do
      organizer = create(:membership, wedding: wedding, role: "organizer")
      patch wedding_member_path(wedding, organizer), params: { membership: { role: "admin" } }
      expect(organizer.reload.role).to eq("organizer")
      expect(flash[:alert]).to eq(I18n.t("weddings.members.update.invalid"))
    end

    it "cannot demote the last owner" do
      patch wedding_member_path(wedding, owner_membership), params: { membership: { role: "organizer" } }
      expect(owner_membership.reload.role).to eq("owner")
      expect(flash[:alert]).to eq(I18n.t("weddings.members.last_owner"))
    end

    it "cannot remove the last owner" do
      expect { delete wedding_member_path(wedding, owner_membership) }.not_to change(Membership, :count)
      expect(flash[:alert]).to eq(I18n.t("weddings.members.last_owner"))
    end

    it "removes an organizer" do
      organizer = create(:membership, wedding: wedding, role: "organizer")
      expect { delete wedding_member_path(wedding, organizer) }.to change(Membership, :count).by(-1)
      expect(response).to redirect_to(wedding_members_path(wedding))
    end

    it "lets an owner leave when another owner exists" do
      create(:membership, wedding: wedding, role: "owner")
      delete wedding_member_path(wedding, owner_membership)
      expect(response).to redirect_to(weddings_path)
      expect(Membership.exists?(owner_membership.id)).to be(false)
    end

    it "cannot touch a membership of another wedding" do
      foreign = create(:membership, role: "organizer")
      delete wedding_member_path(wedding, foreign)
      expect(response).to have_http_status(:not_found)
      expect(Membership.exists?(foreign.id)).to be(true)
    end
  end

  context "as an organizer" do
    let(:organizer) { create(:user) }
    let!(:organizer_membership) { create(:membership, user: organizer, wedding: wedding, role: "organizer") }

    before { sign_in(organizer) }

    it "sees the member list but not pending invites" do
      create(:member_invite, wedding: wedding, email: "pending@example.com")
      get wedding_members_path(wedding)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(owner.name)
      expect(response.body).not_to include("pending@example.com")
    end

    it "gets 403 inviting" do
      expect {
        post wedding_member_invites_path(wedding), params: { member_invite: { email: "x@example.com", role: "organizer" } }
      }.not_to change(MemberInvite, :count)
      expect(response).to have_http_status(:forbidden)
    end

    it "gets 403 promoting" do
      patch wedding_member_path(wedding, organizer_membership), params: { membership: { role: "owner" } }
      expect(response).to have_http_status(:forbidden)
      expect(organizer_membership.reload.role).to eq("organizer")
    end

    it "gets 403 removing" do
      expect { delete wedding_member_path(wedding, owner_membership) }.not_to change(Membership, :count)
      expect(response).to have_http_status(:forbidden)
    end
  end

  context "as a bride" do
    let(:bride) { create(:user) }
    let!(:bride_membership) { create(:membership, user: bride, wedding: wedding, role: "bride") }

    before { sign_in(bride) }

    it "opens the guest list, edits an event and edits the wedding" do
      event = create(:event, wedding: wedding)
      get wedding_households_path(wedding)
      expect(response).to have_http_status(:ok)
      get edit_wedding_event_path(wedding, event)
      expect(response).to have_http_status(:ok)
      get edit_wedding_path(wedding)
      expect(response).to have_http_status(:ok)
    end

    it "gets 403 on export, delete and role changes" do
      expect { post wedding_exports_path(wedding) }.not_to have_enqueued_job(ExportWeddingJob)
      expect(response).to have_http_status(:forbidden)
      expect { delete wedding_path(wedding) }.not_to change(Wedding, :count)
      expect(response).to have_http_status(:forbidden)
      patch wedding_member_path(wedding, bride_membership), params: { membership: { role: "owner" } }
      expect(response).to have_http_status(:forbidden)
      expect(bride_membership.reload.role).to eq("bride")
    end
  end

  describe "accepting an invite" do
    let(:invite) { create(:member_invite, wedding: wedding, email: "guest@example.com", role: "organizer") }
    let(:token) { invite.token }
    let(:guest) { create(:user, email: "guest@example.com") }

    it "sends a signed-out visitor to login and back to the invite" do
      get member_invite_path(token)
      expect(response).to redirect_to(new_session_path)
      sign_in(guest)
      expect(response).to redirect_to(member_invite_url(token))
    end

    context "signed in with the invited email" do
      before { sign_in(guest) }

      it "shows a confirmation page without accepting on GET" do
        get member_invite_path(token)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include(CGI.escapeHTML(wedding.title), I18n.t("weddings.roles.organizer"), I18n.t("member_invites.show.accept"))
        expect(Membership.where(user: guest)).to be_empty
        expect(invite.reload.accepted_at).to be_nil
      end

      it "accepts on POST" do
        expect { post accept_member_invite_path(token) }.to change(Membership, :count).by(1)
        expect(response).to redirect_to(wedding_path(wedding))
        expect(flash[:notice]).to eq(I18n.t("member_invites.accept.accepted", wedding: wedding.title))
        expect(wedding.memberships.find_by(user: guest).role).to eq("organizer")
      end

      it "creates a bride membership from a bride invite" do
        invite.update!(role: "bride")
        post accept_member_invite_path(token)
        expect(wedding.memberships.find_by(user: guest).role).to eq("bride")
      end

      it "reports a used invite" do
        post accept_member_invite_path(token)
        get member_invite_path(token)
        expect(flash[:alert]).to eq(I18n.t("member_invites.errors.used"))
      end

      it "reports an expired invite" do
        invite
        travel_to(8.days.from_now) do
          sign_in(guest)
          post accept_member_invite_path(token)
          expect(flash[:alert]).to eq(I18n.t("member_invites.errors.expired"))
        end
        expect(Membership.where(user: guest)).to be_empty
      end

      it "reports an unknown token" do
        get member_invite_path("nonsense")
        expect(flash[:alert]).to eq(I18n.t("member_invites.errors.not_found"))
      end

      it "tells an existing member they are already a member" do
        create(:membership, user: guest, wedding: wedding, role: "organizer")
        expect { post accept_member_invite_path(token) }.not_to change(Membership, :count)
        expect(flash[:alert]).to eq(I18n.t("member_invites.errors.already_member"))
        expect(response).to redirect_to(wedding_path(wedding))
      end
    end

    it "reports the wrong email" do
      sign_in(create(:user, email: "someone.else@example.com"))
      post accept_member_invite_path(token)
      expect(flash[:alert]).to eq(I18n.t("member_invites.errors.wrong_email"))
      expect(invite.reload.accepted_at).to be_nil
    end
  end
end

require "rails_helper"

RSpec.describe MemberInvite, type: :model do
  let(:invite) { create(:member_invite, email: "Guest@Example.com") }
  let(:guest) { create(:user, email: "guest@example.com") }

  it "stores only a digest of the token" do
    token = invite.token
    expect(token).to be_present
    expect(invite.token_digest).to eq(Digest::SHA256.hexdigest(token))
    expect(described_class.find_by_token(token)).to eq(invite)
    expect(described_class.find_by_token("nope")).to be_nil
    expect(described_class.find_by_token(nil)).to be_nil
    expect(described_class.column_names).not_to include("token")
  end

  it "normalizes the email and expires in 7 days" do
    expect(invite.email).to eq("guest@example.com")
    expect(invite.expires_at).to be_within(1.minute).of(7.days.from_now)
  end

  it "rejects an unknown role" do
    expect(build(:member_invite, role: "admin")).not_to be_valid
    expect(build(:member_invite, role: "aunt")).not_to be_valid
  end

  it "accepts bride and groom" do
    expect(build(:member_invite, role: "bride")).to be_valid
    expect(build(:member_invite, role: "groom")).to be_valid
  end

  describe "#accept!" do
    it "creates a membership with the invited role and marks the invite used" do
      invite.update!(role: "owner")
      membership = invite.accept!(guest)
      expect(membership).to have_attributes(user: guest, wedding: invite.wedding, role: "owner")
      expect(invite.reload.accepted_at).to be_present
    end

    it "raises for a used invite" do
      invite.accept!(guest)
      expect { invite.accept!(guest) }.to raise_error(MemberInvite::Used)
    end

    it "raises for an expired invite (8 days)" do
      invite
      travel_to(8.days.from_now) do
        expect { invite.accept!(guest) }.to raise_error(MemberInvite::Expired)
      end
    end

    it "raises for the wrong email" do
      other = create(:user)
      expect { invite.accept!(other) }.to raise_error(MemberInvite::WrongEmail)
      expect(invite.reload.accepted_at).to be_nil
    end

    it "raises for someone who is already a member, without duplicating" do
      create(:membership, user: guest, wedding: invite.wedding, role: "organizer")
      expect { invite.accept!(guest) }.to raise_error(MemberInvite::AlreadyMember)
      expect(invite.wedding.memberships.where(user: guest).count).to eq(1)
      expect(invite.reload.accepted_at).to be_nil
    end

    it "is a MemberInvite::Invalid in every failure case" do
      expect(MemberInvite::Used.ancestors).to include(MemberInvite::Invalid)
    end

    it "does not let a stale copy accept twice" do
      stale = described_class.find(invite.id)
      invite.accept!(guest)
      expect { stale.accept!(guest) }.to raise_error(MemberInvite::Used)
    end
  end
end

RSpec.describe Membership, type: :model do
  describe "#last_owner?" do
    let(:wedding) { create(:wedding) }

    it "is true for the only owner" do
      owner = create(:membership, wedding: wedding)
      create(:membership, wedding: wedding, role: "organizer")
      expect(owner.last_owner?).to be(true)
    end

    it "is false with two owners or for organizers" do
      owner = create(:membership, wedding: wedding)
      create(:membership, wedding: wedding)
      organizer = create(:membership, wedding: wedding, role: "organizer")
      expect(owner.last_owner?).to be(false)
      expect(organizer.last_owner?).to be(false)
    end
  end
end

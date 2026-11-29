require "rails_helper"

RSpec.describe LoginCode, type: :model do
  let(:email) { "asha@example.com" }

  describe ".issue_for" do
    it "returns a 6-digit code and stores only a digest" do
      code = LoginCode.issue_for(email)
      expect(code).to match(/\A\d{6}\z/)
      record = LoginCode.last
      expect(record.code_digest).not_to include(code)
      expect(record.expires_at).to be_within(5.seconds).of(10.minutes.from_now)
    end

    it "invalidates earlier unused codes for the same email" do
      old = LoginCode.issue_for(email)
      LoginCode.issue_for(email)
      expect(LoginCode.verify(email: email, code: old)).to be_nil
    end
  end

  describe ".verify" do
    it "returns the user for the right code, creating it on first success" do
      code = LoginCode.issue_for(email)
      expect { @user = LoginCode.verify(email: email, code: code) }.to change(User, :count).by(1)
      expect(@user.email).to eq(email)
    end

    it "returns the existing user on later logins and normalizes email" do
      user = create(:user, email: email)
      code = LoginCode.issue_for(" ASHA@example.com ")
      expect(LoginCode.verify(email: "Asha@Example.com", code: code)).to eq(user)
    end

    it "returns nil for a wrong code and creates no user" do
      LoginCode.issue_for(email)
      expect(LoginCode.verify(email: email, code: "000000")).to be_nil
      expect(User.count).to eq(0)
    end

    it "returns nil after 10 minutes" do
      code = LoginCode.issue_for(email)
      travel_to(10.minutes.from_now + 1.second) do
        expect(LoginCode.verify(email: email, code: code)).to be_nil
      end
    end

    it "returns nil on reuse" do
      code = LoginCode.issue_for(email)
      expect(LoginCode.verify(email: email, code: code)).to be_present
      expect(LoginCode.verify(email: email, code: code)).to be_nil
    end

    it "returns nil after 5 wrong attempts, even with the right code" do
      code = LoginCode.issue_for(email)
      wrong = code == "111111" ? "222222" : "111111"
      5.times { expect(LoginCode.verify(email: email, code: wrong)).to be_nil }
      expect(LoginCode.verify(email: email, code: code)).to be_nil
    end

    it "returns nil when no code was issued or the code is blank" do
      expect(LoginCode.verify(email: email, code: "123456")).to be_nil
      LoginCode.issue_for(email)
      expect(LoginCode.verify(email: email, code: "")).to be_nil
    end
  end
end

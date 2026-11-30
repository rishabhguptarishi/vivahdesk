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

    it "keeps earlier codes valid, so repeated requests cannot lock the owner out" do
      old = LoginCode.issue_for(email)
      LoginCode.issue_for(email)
      expect(LoginCode.verify(email: email, code: old)).to be_present
    end

    context "with a real cache" do
      around do |example|
        original = Rails.cache
        Rails.cache = ActiveSupport::Cache::MemoryStore.new
        example.run
      ensure
        Rails.cache = original
      end

      it "issues at most 3 codes per email in 10 minutes" do
        3.times { expect(LoginCode.issue_for(email)).to be_present }
        expect { expect(LoginCode.issue_for(email)).to be_nil }.not_to change(LoginCode, :count)
        expect(LoginCode.issue_for("someone-else@example.com")).to be_present
      end

      it "counts case and whitespace variants of the email together" do
        3.times { LoginCode.issue_for(email) }
        expect(LoginCode.issue_for("  ASHA@Example.com ")).to be_nil
      end

      it "allows issuing again after the window" do
        3.times { LoginCode.issue_for(email) }
        travel_to(10.minutes.from_now + 1.second) { expect(LoginCode.issue_for(email)).to be_present }
      end

      it "keys the counter on a digest, never the raw email" do
        LoginCode.issue_for(email)
        keys = Rails.cache.instance_variable_get(:@data).keys
        expect(keys).not_to be_empty
        expect(keys.join).not_to include("asha")
      end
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

    it "accepts any of the newest 3 live codes and then voids them all" do
      codes = Array.new(4) { LoginCode.issue_for(email) }
      expect(LoginCode.verify(email: email, code: codes.first)).to be_nil # fourth newest is out of range
      expect(LoginCode.verify(email: email, code: codes[1])).to be_present
      expect(LoginCode.verify(email: email, code: codes.last)).to be_nil
      expect(LoginCode.active.where(email: email)).to be_empty
    end

    it "counts wrong attempts per code" do
      first = LoginCode.issue_for(email)
      second = LoginCode.issue_for(email)
      2.times { LoginCode.verify(email: email, code: "000000") }
      expect(LoginCode.where(email: email).pluck(:attempts)).to eq([ 2, 2 ])
      expect(LoginCode.verify(email: email, code: first)).to be_present
      expect(second).to be_present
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

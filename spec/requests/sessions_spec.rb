require "rails_helper"

RSpec.describe "Sessions", type: :request do
  let(:email) { "asha@example.com" }

  def last_code
    ActionMailer::Base.deliveries.last.text_part.body.to_s[/\b\d{6}\b/]
  end

  describe "GET /session/new" do
    it "renders the email form" do
      get new_session_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(I18n.t("sessions.new.title"))
    end
  end

  describe "POST /session with an email" do
    it "sends exactly one mail containing the code" do
      expect { post session_path, params: { email: email } }
        .to change { ActionMailer::Base.deliveries.size }.by(1)
      mail = ActionMailer::Base.deliveries.last
      expect(mail.to).to eq([ email ])
      expect(last_code).to match(/\A\d{6}\z/)
      expect(response).to redirect_to(new_session_path)
    end

    it "shows the code step afterwards" do
      post session_path, params: { email: email }
      follow_redirect!
      expect(response.body).to include(I18n.t("sessions.code.title"))
    end

    it "rejects an invalid email without sending mail" do
      expect { post session_path, params: { email: "nope" } }
        .not_to(change { ActionMailer::Base.deliveries.size })
      expect(response).to redirect_to(new_session_path)
    end
  end

  describe "POST /session with email and code" do
    it "starts a session and lets the user into protected pages" do
      post session_path, params: { email: email }
      post session_path, params: { email: email, code: last_code }
      expect(response).to redirect_to(root_url)
      expect(Session.count).to eq(1)
      expect(Session.last.user.email).to eq(email)
      expect(cookies[:session_id]).to be_present
    end

    it "does not start a session for a wrong code" do
      post session_path, params: { email: email }
      post session_path, params: { email: email, code: "000000" }
      expect(response).to redirect_to(new_session_path)
      expect(Session.count).to eq(0)
    end
  end

  describe "resend and change email" do
    it "resend issues a new code and the earlier one still works" do
      post session_path, params: { email: email }
      old = last_code
      follow_redirect!
      expect(response.body).to include(I18n.t("sessions.code.resend"))
      expect { post session_path, params: { email: email } }
        .to change { ActionMailer::Base.deliveries.size }.by(1)
      expect(last_code).not_to eq(old)
      post session_path, params: { email: email, code: old }
      expect(Session.count).to eq(1)
    end

    it "change email clears the pending email and shows the email form" do
      post session_path, params: { email: email }
      delete pending_session_path
      expect(response).to redirect_to(new_session_path)
      follow_redirect!
      expect(response.body).to include(I18n.t("sessions.new.submit"))
      expect(response.body).not_to include(I18n.t("sessions.code.title"))
    end
  end

  describe "protected pages" do
    it "redirects anonymous visitors to sign in" do
      get root_path
      expect(response).to redirect_to(new_session_path)
    end
  end

  describe "DELETE /session" do
    it "ends the session" do
      post session_path, params: { email: email }
      post session_path, params: { email: email, code: last_code }
      delete session_path
      expect(response).to redirect_to(new_session_path)
      expect(Session.count).to eq(0)
    end
  end

  describe "rate limiting" do
    around do |example|
      original = Rails.cache
      Rails.cache = ActiveSupport::Cache::MemoryStore.new
      example.run
    ensure
      Rails.cache = original
    end

    it "sends at most 3 codes per email in 10 minutes but answers the same every time" do
      3.times { post session_path, params: { email: email } }
      codes = LoginCode.where(email: email).count
      expect(codes).to eq(3)

      expect { post session_path, params: { email: email.upcase } }
        .not_to(change { ActionMailer::Base.deliveries.size })
      expect(LoginCode.where(email: email).count).to eq(3)
      expect(response).to redirect_to(new_session_path)
      expect(flash[:alert]).to be_nil
      expect(session[:pending_login_email]).to eq(email)
    end

    it "limits create to 5 per minute" do
      5.times { post session_path, params: { email: email } }
      expect(response).to redirect_to(new_session_path)
      expect { post session_path, params: { email: email } }
        .not_to(change { ActionMailer::Base.deliveries.size })
      expect(flash[:alert]).to eq(I18n.t("sessions.rate_limited"))
    end
  end
end

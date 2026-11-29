class LoginCodeMailer < ApplicationMailer
  def code(email, code)
    @code = code
    @minutes = LoginCode::LIFETIME.in_minutes.to_i
    mail to: email, subject: t(".subject", app: t("app.name"))
  end
end

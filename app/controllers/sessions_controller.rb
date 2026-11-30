class SessionsController < ApplicationController
  # Late-bound so the cache store can be swapped (rate_limit captures `store:` once).
  module RateLimitStore
    def self.increment(*, **) = Rails.cache.increment(*, **)
  end

  allow_unauthenticated_access only: %i[ new create clear_pending ]
  rate_limit to: 5, within: 1.minute, only: :create, store: RateLimitStore,
    with: -> { redirect_to new_session_path, alert: t("sessions.rate_limited") }

  def new
    @pending_email = session[:pending_login_email]
  end

  def create
    email = params[:email].to_s.strip.downcase
    return redirect_to(new_session_path, alert: t("sessions.invalid_email")) unless email.match?(URI::MailTo::EMAIL_REGEXP)

    if params[:code].present?
      verify_code(email)
    else
      send_code(email)
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_path, status: :see_other
  end

  def clear_pending
    session.delete(:pending_login_email)
    redirect_to new_session_path, status: :see_other
  end

  private
    def send_code(email)
      # Over the per-email cap there is no code and no mail, but the answer is
      # the same as for success so the cap cannot be used to probe addresses.
      code = LoginCode.issue_for(email)
      LoginCodeMailer.code(email, code).deliver_now if code
      session[:pending_login_email] = email
      redirect_to new_session_path
    end

    def verify_code(email)
      if (user = LoginCode.verify(email: email, code: params[:code]))
        session.delete(:pending_login_email)
        start_new_session_for user
        redirect_to after_authentication_url
      else
        session[:pending_login_email] = email
        redirect_to new_session_path, alert: t("sessions.invalid_code")
      end
    end
end

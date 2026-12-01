class Guest::LoginsController < ApplicationController
  include GuestAuthentication

  def new
    return redirect_to family_path if current_guest_session

    load_pending
  end

  # Known and unknown numbers (and an over-limit number) get the same answer:
  # the page never says whether a number is on a family before it is verified.
  def create
    phone = PhoneNumber.normalize(params[:phone])
    sender = Otp.sender
    channels = sender.channels
    return render_new(:unprocessable_content, alert: t("guest.logins.invalid_phone")) unless phone
    return render_new(:ok, alert: t("guest.logins.unavailable")) if channels.empty?

    requested = params[:channel].to_s.to_sym
    channel = channels.include?(requested) ? requested : channels.first
    session[pending_key] = phone
    session[channel_key] = channel.to_s

    code = PhoneLoginCode.issue_for(wedding: @wedding, phone:)
    if code
      begin
        sender.deliver(phone:, code:, channel:, wedding_title: @wedding.title, locale: I18n.locale)
      rescue Otp::DeliveryError => e
        Rails.logger.warn("[otp] delivery failed: #{e.class}")
        try_sms = channel == :whatsapp && channels.include?(:sms)
        return redirect_to new_login_path, alert: try_sms ? t("guest.logins.send_failed_try_sms") : t("guest.logins.send_failed")
      end
    end
    channel_name = channel == :sms ? t("guest.logins.channel_sms") : t("guest.logins.channel_whatsapp")
    redirect_to new_login_path, notice: t("guest.logins.code_sent", channel: channel_name, phone: PhoneNumber.mask(phone))
  end

  def verify
    phone = session[pending_key]
    return redirect_to(new_login_path) unless phone
    return render_new(:unprocessable_content, alert: t("guest.logins.invalid_code")) unless PhoneLoginCode.verify(wedding: @wedding, phone:, code: params[:code].to_s.strip)

    session.delete(pending_key)
    session.delete(channel_key)
    households = @wedding.households_for_phone(phone).to_a
    case households.size
    when 1
      start_guest_session(households.first, phone)
      forget_verified_phone
      redirect_to family_path, notice: t("guest.logins.logged_in")
    when 0
      remember_verified_phone(phone)
      redirect_to guest_lookup_path(invite_token: @wedding.invite_token, locale: chosen_locale), notice: t("guest.logins.number_verified")
    else
      remember_verified_phone(phone)
      redirect_to choose_guest_login_path(invite_token: @wedding.invite_token, locale: chosen_locale)
    end
  end

  def change_number
    session.delete(pending_key)
    session.delete(channel_key)
    redirect_to new_login_path, status: :see_other
  end

  def choose
    load_choices or return
  end

  def pick
    load_choices or return
    household = @households.find { |h| h.id.to_s == params[:household_id].to_s }
    return render("guest/invites/invalid", status: :not_found) unless household

    start_guest_session(household, verified_phone)
    forget_verified_phone
    redirect_to family_path, notice: t("guest.logins.logged_in")
  end

  def destroy
    current_guest_session&.destroy
    cookies.delete(guest_cookie_name)
    forget_verified_phone
    redirect_to invite_path, notice: t("guest.logins.logged_out"), status: :see_other
  end

  private

  def pending_key = "guest_pending_phone_#{@wedding.id}"
  def channel_key = "guest_pending_channel_#{@wedding.id}"
  def new_login_path = new_guest_login_path(invite_token: @wedding.invite_token, locale: chosen_locale)
  def family_path = guest_rsvp_path(invite_token: @wedding.invite_token, locale: chosen_locale)
  def invite_path = guest_invite_path(invite_token: @wedding.invite_token, locale: chosen_locale)

  def load_pending
    @pending_phone = session[pending_key]
    channels = Otp.sender.channels
    @offer_sms = @pending_phone.present? && session[channel_key] == "whatsapp" && channels.include?(:sms)
  end

  def render_new(status, alert:)
    load_pending
    flash.now[:alert] = alert
    render :new, status:
  end

  # The families on the verified number; false (after redirecting) without one.
  def load_choices
    phone = verified_phone
    @households = phone ? @wedding.households_for_phone(phone).order(:name).to_a : []
    return true if @households.any?

    redirect_to new_login_path
    false
  end
end

# The family's login numbers: the phones of its members. Same session, headers
# and locale as the family page; only this household's members are reachable.
class Guest::LoginNumbersController < Guest::RsvpsController
  def create
    Household.transaction do
      @household.lock!
      add_number
    end
    redirect_back_to_section
  end

  def destroy
    member = @household.guests.find(params[:id])
    removed = Household.transaction do
      @household.lock!
      member.reload
      removable?(member) && remove_number(member)
    end
    return refuse_removal unless removed

    redirect_back_to_section(notice: t("guest.login_numbers.removed", name: member.name))
  end

  private

  def add_number
    member = target_member
    member.phone = params[:phone].to_s
    if member.phone.blank?
      flash[:alert] = t("guest.login_numbers.invalid_phone")
    elsif member.save
      log(:login_number_added, new_value: "#{member.name}: #{PhoneNumber.mask(member.phone)}")
      flash[:notice] = t("guest.login_numbers.added", name: member.name)
    else
      flash[:alert] = failure_message(member)
    end
  end

  # An existing member of this family without a number, or a new member.
  def target_member
    return @household.guests.where(phone: nil).find(params[:guest_id]) unless new_member?

    @household.guests.build(name: params[:name].to_s.squish, age_group: "adult", added_by_guest: true)
  end

  def new_member? = params[:guest_id].blank? || params[:guest_id] == "new"

  def failure_message(member)
    details = member.errors.details[:phone].pluck(:error)
    if details.include?(:taken_in_wedding) then t("guest.login_numbers.taken")
    elsif details.any? then t("guest.login_numbers.invalid_phone")
    else member.errors.full_messages.to_sentence
    end
  end

  def remove_number(member)
    old_phone = member.phone
    member.update!(phone: nil)
    log(:login_number_removed, old_value: "#{member.name}: #{PhoneNumber.mask(old_phone)}")
    true
  end

  def removable?(member)
    member.phone.present? && member.phone != current_guest_session.phone && @household.login_numbers.size > 1
  end

  def refuse_removal
    flash.now[:alert] = t("guest.login_numbers.cannot_remove_own")
    render_page(status: :forbidden)
  end

  def log(kind, old_value: nil, new_value: nil)
    RsvpChange.create!(wedding_id: @wedding.id, household_id: @household.id, kind: kind.to_s, old_value:, new_value:,
                       actor_label: RsvpChange.actor_label(current_guest_session))
  end

  def redirect_back_to_section(notice: nil)
    flash[:notice] = notice if notice
    redirect_to guest_rsvp_path(invite_token: @wedding.invite_token, locale: chosen_locale, anchor: "login-numbers"), status: :see_other
  end
end

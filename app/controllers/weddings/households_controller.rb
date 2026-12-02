class Weddings::HouseholdsController < ApplicationController
  include WeddingScoped
  before_action :set_household, only: %i[edit update destroy review]

  def index
    @households = Guests::Filter.new(Current.wedding, params).call.includes(:guests, :family_travel_plan)
    @filtered = Guests::Filter::KEYS.any? { |key| params[key].present? }
  end

  def new
    @household = Current.wedding.households.build
  end

  def create
    @household = Current.wedding.households.build
    if save_household
      redirect_to wedding_households_path(Current.wedding), notice: t(".created")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit; end

  def update
    if save_household
      redirect_to wedding_households_path(Current.wedding), notice: t(".updated")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @household.destroy!
    redirect_to wedding_households_path(Current.wedding), notice: t(".destroyed"), status: :see_other
  end

  def quick_add
    count = Guests::QuickAdd.call(Current.wedding, params[:text], side: params[:side])
    if count.zero?
      redirect_to wedding_households_path(Current.wedding), alert: t(".empty")
    else
      redirect_to wedding_households_path(Current.wedding), notice: t(".added", count: count)
    end
  rescue Guests::QuickAdd::InvalidLine => e
    redirect_to wedding_households_path(Current.wedding), alert: t(".invalid", line: e.line, reason: e.reason)
  end

  # The organizer has looked at the members the family added.
  def review
    @household.guests.where(added_by_guest: true, reviewed_at: nil).update_all(reviewed_at: Time.current)
    redirect_to wedding_households_path(Current.wedding), notice: t(".reviewed", name: @household.name), status: :see_other
  end

  private

  def set_household
    @household = Current.wedding.households.kept.find(params[:id])
  end

  # Rails accepts members as an indexed hash or as an array of hashes; both are
  # turned into the indexed form (keys "0", "1", ...) the rest of the controller
  # relies on, so a crafted array cannot reach code that expects a hash.
  def household_params
    attrs = params.expect(household: [ :name, :side, :phone, :notes, :locale,
                                      { guests_attributes: [ %i[id name age_group relation phone _destroy] ] } ]).to_h
    members = attrs[:guests_attributes]
    attrs[:guests_attributes] = members.each_with_index.to_h { |row, index| [ index.to_s, row ] } if members.is_a?(Array)
    attrs
  end

  # Saves the household and its members, then moves the main-contact flag to
  # the member picked with the radio (when one was). The main contact is never
  # removed here.
  def save_household
    attrs = household_params
    protect_main_contact(attrs[:guests_attributes])
    @household.assign_attributes(attrs)
    target = chosen_main_contact(attrs[:guests_attributes])
    copy_phone_to_main_contact(target)
    Household.transaction do
      raise ActiveRecord::Rollback unless @household.save

      move_main_contact(target) if target
      true
    end
  end

  # The household-level phone is not a login number by itself: logging in is by
  # members' phones. So it goes onto the main contact when they have none (the
  # Guest validation then keeps it unique in the wedding). A family without
  # members has nowhere to put it. Only a new family or a changed phone is
  # copied, so editing anything else never brings back a number the organizer
  # removed from the main contact, or trips over an old duplicate.
  def copy_phone_to_main_contact(target)
    return if @household.phone.blank?
    return if @household.persisted? && PhoneNumber.normalize(@household.phone.to_s.strip) == @household.phone_was

    members = @household.guests.reject(&:marked_for_destruction?)
    main = target || members.find(&:main_contact?) || members.first
    main.phone = @household.phone if main && main.phone.blank?
  end

  def protect_main_contact(guests)
    return unless guests

    main = @household.main_contact&.id.to_s if @household.persisted?
    guests.each_value { |attrs| attrs[:_destroy] = "0" if main.present? && attrs[:id].to_s == main }
  end

  # The member the main_contact radio points at: the radio value is the row key
  # of guests_attributes, so a new row is found by its position among new rows.
  def chosen_main_contact(guests)
    key = params[:main_contact].to_s
    return if guests.blank? || key.blank? || !guests.key?(key)

    row = guests[key]
    return @household.guests.find { |guest| guest.id.to_s == row[:id].to_s } if row[:id].present?

    new_keys = guests.select { |_, attrs| attrs[:id].blank? && attrs[:name].present? }.keys
    @household.guests.select(&:new_record?)[new_keys.index(key).to_i] if new_keys.include?(key)
  end

  def move_main_contact(guest)
    return if guest.destroyed? || guest.main_contact?

    Guest.where(household_id: @household.id, main_contact: true).update_all(main_contact: false)
    guest.update_columns(main_contact: true)
  end
end

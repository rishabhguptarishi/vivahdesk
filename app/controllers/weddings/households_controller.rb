class Weddings::HouseholdsController < ApplicationController
  include WeddingScoped
  before_action :set_household, only: %i[edit update destroy]
  before_action :set_events, only: %i[index new create edit update]

  def index
    @households = Guests::Filter.new(Current.wedding, params).call.includes(:guests, :event_invitations)
    @filtered = filter_params.values.any?(&:present?)
  end

  def new
    @household = Current.wedding.households.build
    @invited_ids = event_ids
  end

  def create
    @household = Current.wedding.households.build
    attrs = household_params
    @invited_ids = requested_event_ids(attrs.delete(:event_ids)) || event_ids
    @household.assign_attributes(attrs)
    if save_with_invitations
      redirect_to wedding_households_path(Current.wedding), notice: t(".created")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
    @invited_ids = @household.event_invitations.map(&:event_id)
  end

  def update
    attrs = household_params
    @invited_ids = requested_event_ids(attrs.delete(:event_ids)) || @household.event_invitations.pluck(:event_id)
    @household.assign_attributes(attrs)
    if save_with_invitations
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
  end

  private

  def set_household
    @household = Current.wedding.households.kept.find(params[:id])
  end

  def filter_params = params.permit(:side, :status, :event_id, :meal, :unshared, :q).to_h

  def household_params
    params.expect(household: [ :name, :side, :phone, :notes, :seats_allowed, :locale,
                               { event_ids: [], guests_attributes: [ %i[id name age_group meal_preference dietary_notes phone _destroy] ] } ])
  end

  def set_events = @events = Current.wedding.events.to_a

  def event_ids = @events.map(&:id)

  # nil when the form did not send the list at all; otherwise only this wedding's events.
  def requested_event_ids(raw)
    return if raw.nil?

    event_ids & Array(raw).compact_blank.map(&:to_i)
  end

  # Saves the household and syncs its invitations in one transaction. Removing an
  # invitation goes through destroy so the RSVP rows are dropped by Rsvps::Sync.
  def save_with_invitations
    Household.transaction do
      raise ActiveRecord::Rollback unless @household.save

      current = @household.event_invitations.to_a
      current.reject { |invitation| @invited_ids.include?(invitation.event_id) }.each(&:destroy!)
      (@invited_ids - current.map(&:event_id)).each { |id| @household.event_invitations.create!(event_id: id) }
      true
    end
  end
end

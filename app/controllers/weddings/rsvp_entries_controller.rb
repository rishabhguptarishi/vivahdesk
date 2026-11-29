# Lets an organizer record a household's answers (phone call, in person) with
# the same form guests use. Organizers are never locked out by the deadline.
class Weddings::RsvpEntriesController < ApplicationController
  include WeddingScoped
  before_action :set_household

  def edit
    render_page
  end

  def update
    result = Guests::SubmitRsvp.call(household: @household, answers: answers_param, new_guests: new_guests_param,
                                     source: :organizer, actor: Current.user, enforce_deadline: false)
    unless result.ok?
      flash.now[:alert] = result.errors.to_sentence
      return render_page(status: :unprocessable_content)
    end

    flash[:alert] = result.errors.to_sentence if result.errors.any?
    redirect_to edit_wedding_household_rsvp_path(Current.wedding, @household), notice: t(".saved"), status: :see_other
  end

  private

  def set_household
    @household = Current.wedding.households.kept.find(params[:household_id])
  end

  def answers_param = params.fetch(:answers, {}).then { |value| value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : {} }

  def new_guests_param
    value = params[:new_guests]
    value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h.values : []
  end

  def render_page(status: :ok)
    @events = @household.events.merge(Event.ordered).to_a
    @guests = @household.guests.order(:id).to_a
    @rsvps = Rsvp.where(guest_id: @guests.map(&:id)).index_by { |rsvp| [ rsvp.guest_id, rsvp.event_id ] }
    @new_rows = @guests.any? && @events.any? ? @household.open_seats : 0
    @changes = @household.rsvp_changes.includes(rsvp: %i[guest event]).order(created_at: :desc, id: :desc)
    render :edit, status:
  end
end

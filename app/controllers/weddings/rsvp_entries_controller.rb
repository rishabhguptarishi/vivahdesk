# Lets an organizer record a household's answers (phone call, in person) with
# the same form guests use. Organizers are never locked out by the deadline.
class Weddings::RsvpEntriesController < ApplicationController
  include WeddingScoped
  include ResponseParams
  before_action :set_household

  def edit
    render_page
  end

  def update
    result = Households::SubmitResponse.call(household: @household, params: response_params,
                                             source: :organizer, actor: Current.user, enforce_deadline: false)
    unless result.ok?
      flash.now[:alert] = result.errors.to_sentence
      return render_page(status: :unprocessable_content)
    end

    redirect_to edit_wedding_household_rsvp_path(Current.wedding, @household), notice: t(".saved"), status: :see_other
  end

  private

  def set_household
    @household = Current.wedding.households.kept.find(params[:household_id])
  end

  def render_page(status: :ok)
    load_response_form
    @changes = @household.rsvp_changes.order(created_at: :desc, id: :desc)
    render :edit, status:
  end
end

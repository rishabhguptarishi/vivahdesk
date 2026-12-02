class Weddings::EventsController < ApplicationController
  include WeddingScoped
  before_action :set_event, only: %i[edit update destroy move duplicate]
  around_action :use_wedding_zone, only: %i[create update]

  def index
    @events = Current.wedding.events
  end

  def new
    @event = Current.wedding.events.build(address: Current.wedding.address, place_id: Current.wedding.place_id)
  end

  def create
    @event = Current.wedding.events.build(event_params)
    if @event.save
      redirect_to wedding_events_path(Current.wedding), notice: t(".created")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit; end

  def update
    if @event.update(event_params)
      redirect_to wedding_events_path(Current.wedding), notice: t(".updated")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @event.destroy!
    redirect_to wedding_events_path(Current.wedding), notice: t(".destroyed")
  end

  def move
    @event.move_to(params[:position].to_i)
    redirect_to wedding_events_path(Current.wedding), notice: t(".moved")
  end

  def duplicate
    copy = @event.duplicate
    copy.save!
    redirect_to edit_wedding_event_path(Current.wedding, copy), notice: t(".duplicated")
  end

  private

  def set_event
    @event = Current.wedding.events.find(params[:id])
  end

  # datetime-local values carry no zone; read them in the wedding's zone.
  def use_wedding_zone(&)
    Time.use_zone(Current.wedding.time_zone, &)
  end

  def event_params
    params.expect(event: %i[name kind starts_at ends_at venue_name address place_id dress_code notes visible_to_guests remind_minutes_before])
  end
end

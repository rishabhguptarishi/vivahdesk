class Weddings::DashboardsController < ApplicationController
  include WeddingScoped

  def show
    @wedding = Current.wedding
    headcount = Headcount.new(@wedding)
    @events = @wedding.events.to_a
    @event_results = @events.index_with { |event| headcount.for(event) }
    @overall = headcount.for(nil)
    @days_until = days_until_start
    @changes = RsvpChange.where(wedding: @wedding).includes(:household, rsvp: %i[guest event])
                         .order(created_at: :desc, id: :desc).limit(10)
  end

  private

  # Whole days from today to the first day, both in the wedding's time zone.
  def days_until_start
    return unless @wedding.starts_on

    days = (@wedding.starts_on - Time.current.in_time_zone(@wedding.time_zone).to_date).to_i
    days if days >= 0
  end
end

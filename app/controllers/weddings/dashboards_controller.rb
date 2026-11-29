class Weddings::DashboardsController < ApplicationController
  include WeddingScoped

  def show
    @wedding = Current.wedding
    @headcount = Headcount.new(@wedding).call
    @arrivals_per_day = arrivals_per_day
    @days_until = days_until_start
    @changes = RsvpChange.where(wedding: @wedding).includes(:household, rsvp: %i[guest event])
                         .order(created_at: :desc, id: :desc).limit(10)
  end

  private

  # People arriving on each date from three days before the wedding to its last
  # day, widened to cover any known arrival date outside that window.
  def arrivals_per_day
    counts = Travel::Schedule.new(@wedding).arrivals.group_by(&:date).transform_values { |rows| rows.sum(&:count) }
    dates = counts.keys
    dates += [ @wedding.starts_on - 3, @wedding.ends_on || @wedding.starts_on ] if @wedding.starts_on
    return {} if dates.empty?

    (dates.min..dates.max).index_with { |date| counts.fetch(date, 0) }
  end

  # Whole days from today to the first day, both in the wedding's time zone.
  def days_until_start
    return unless @wedding.starts_on

    days = (@wedding.starts_on - Time.current.in_time_zone(@wedding.time_zone).to_date).to_i
    days if days >= 0
  end
end

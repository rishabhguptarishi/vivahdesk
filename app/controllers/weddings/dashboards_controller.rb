class Weddings::DashboardsController < ApplicationController
  include WeddingScoped

  MAX_DAYS = 60

  def show
    @wedding = Current.wedding
    @headcount = Headcount.new(@wedding).call
    @arrivals_per_day = arrivals_per_day
    @days_until = days_until_start
    @changes = RsvpChange.where(wedding: @wedding).includes(:household)
                         .order(created_at: :desc, id: :desc).limit(10)
    load_planning
  end

  private

  def load_planning
    today = Time.current.in_time_zone(@wedding.time_zone).to_date
    tasks = @wedding.checklist_tasks
    @open_task_count = tasks.open.count
    @overdue_tasks = tasks.open.where(due_on: ...today).ordered.limit(5)
    @payments_due = Planning::Budget.new(@wedding).due_soon(today:).limit(5)
    @planning_empty = !tasks.exists? && !@wedding.payments.exists? && !@wedding.vendors.exists?
  end

  # People arriving on each date from three days before the wedding to its last
  # day. Known arrival dates widen the window (they are validated to lie near
  # the wedding), nearest first, but only while the list stays within MAX_DAYS
  # entries; dates that would not fit are left out of the list.
  def arrivals_per_day
    counts = Travel::Schedule.new(@wedding).arrivals.group_by(&:date).transform_values { |rows| rows.sum(&:count) }
    first, last = window_bounds(counts.keys)
    return {} unless first

    (first..last).index_with { |date| counts.fetch(date, 0) }
  end

  def window_bounds(known)
    if @wedding.starts_on
      first = @wedding.starts_on - 3
      last = [ [ @wedding.ends_on || @wedding.starts_on, first ].max, first + (MAX_DAYS - 1) ].min
    else
      return if known.empty?

      first = last = known.min
    end
    known.sort_by { |date| date < first ? (first - date) : (date - last) }.each do |date|
      lo, hi = [ first, date ].min, [ last, date ].max
      next unless (hi - lo).to_i < MAX_DAYS

      first = lo
      last = hi
    end
    [ first, last ]
  end

  # Whole days from today to the first day, both in the wedding's time zone.
  def days_until_start
    return unless @wedding.starts_on

    days = (@wedding.starts_on - Time.current.in_time_zone(@wedding.time_zone).to_date).to_i
    days if days >= 0
  end
end

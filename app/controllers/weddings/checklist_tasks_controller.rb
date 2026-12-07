class Weddings::ChecklistTasksController < ApplicationController
  include WeddingScoped
  include SideFilter
  before_action :set_task, only: %i[edit update destroy toggle]

  FILTERS = %w[open mine done overdue].freeze

  helper_method :task_filter, :kept_filters, :today

  def index
    scope = Current.wedding.checklist_tasks.includes(:event, :vendor)
    scope = scope.where(side: side_filter) if side_filter
    scope = case task_filter
    when "mine" then scope.open.where(membership_id: Current.membership.id)
    when "done" then scope.done
    when "overdue" then scope.open.where(due_on: ...today)
    else scope.open
    end
    @tasks = scope.ordered
  end

  def new
    @task = Current.wedding.checklist_tasks.build(side: side_filter || "both")
  end

  def create
    @task = Current.wedding.checklist_tasks.build(task_params)
    assign_assignee
    if @task.save
      redirect_to wedding_checklist_tasks_path(Current.wedding), notice: t(".created")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit; end

  def update
    @task.assign_attributes(task_params)
    assign_assignee
    if @task.save
      redirect_to wedding_checklist_tasks_path(Current.wedding), notice: t(".updated")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @task.destroy!
    redirect_to wedding_checklist_tasks_path(Current.wedding), notice: t(".destroyed")
  end

  def toggle
    @task.toggle!(by: Current.user)
    redirect_to wedding_checklist_tasks_path(Current.wedding, **kept_filters)
  end

  def starter
    added = Planning::StarterList.call(Current.wedding, today:, locale: I18n.locale)
    redirect_to wedding_checklist_tasks_path(Current.wedding),
      notice: added.positive? ? t(".added", count: added) : t(".none")
  end

  private

  def set_task
    @task = Current.wedding.checklist_tasks.find(params[:id])
  end

  def task_filter
    params[:filter].to_s.presence_in(FILTERS) || "open"
  end

  def kept_filters
    { filter: params[:filter].to_s.presence_in(FILTERS), side: side_filter }.compact
  end

  def today
    @today ||= Time.current.in_time_zone(Current.wedding.time_zone).to_date
  end

  def task_params
    permitted = params.require(:checklist_task).permit(:title, :notes, :due_on, :side, :vendor_id, :event_id)
    permitted[:vendor_id] = Current.wedding.vendors.find(permitted[:vendor_id]).id if permitted[:vendor_id].present?
    permitted[:event_id] = Current.wedding.events.find_by(id: permitted[:event_id])&.id if permitted.key?(:event_id)
    permitted
  end

  # A picked member wins over the typed name; both are optional.
  def assign_assignee
    attrs = params.require(:checklist_task)
    return unless attrs.key?(:membership_id) || attrs.key?(:assignee_name)
    member = Current.wedding.memberships.includes(:user).find_by(id: attrs[:membership_id])
    @task.assign(member, attrs[:assignee_name])
  end
end

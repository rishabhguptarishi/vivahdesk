class Weddings::BudgetsController < ApplicationController
  include WeddingScoped
  include SideFilter

  def show
    @budget = Planning::Budget.new(Current.wedding, side: side_filter)
    @today = Time.current.in_time_zone(Current.wedding.time_zone).to_date
    @due_soon = @budget.due_soon(today: @today)
  end

  def update
    attrs = params.require(:budget_line).permit(:category, :side, :planned_rupees)
    line = Current.wedding.budget_lines.find_or_initialize_by(category: attrs[:category], side: attrs[:side].presence || "both")
    back = wedding_budget_path(Current.wedding, side: side_filter)
    if attrs[:planned_rupees].blank?
      line.destroy! if line.persisted?
      redirect_to back, notice: t(".saved")
    elsif line.update(planned_rupees: attrs[:planned_rupees])
      redirect_to back, notice: t(".saved")
    else
      redirect_to back, alert: line.errors.full_messages.to_sentence
    end
  end
end

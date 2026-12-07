class Weddings::BudgetsController < ApplicationController
  include WeddingScoped
  include SideFilter

  def show
    @budget = Planning::Budget.new(Current.wedding, side: side_filter)
    @today = Time.current.in_time_zone(Current.wedding.time_zone).to_date
    @due_soon = @budget.due_soon(today: @today)
    by_category = @budget.rows.index_by(&:category)
    @rows = Planning::CATEGORIES.map do |category|
      by_category.fetch(category) { Planning::Budget::Row.new(category:, planned: nil, committed: 0, paid: 0) }
    end
    # The input edits one line (this side's, or the shared "both" line), so it is
    # pre-filled with that line's amount, not the row total shown above it.
    @editable = Current.wedding.budget_lines.where(side: side_filter || "both").pluck(:category, :planned_rupees).to_h
    loose = Current.wedding.payments.where(vendor_id: nil)
    loose = loose.where(side: side_filter) if side_filter
    @loose_payments = loose.order(:due_on, :id)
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

class Weddings::PaymentsController < ApplicationController
  include WeddingScoped
  before_action :set_payment, only: %i[edit update destroy mark_paid]

  def new
    @payment = Current.wedding.payments.build
    if params[:vendor_id].present?
      vendor = Current.wedding.vendors.find(params[:vendor_id])
      @payment.assign_attributes(vendor:, side: vendor.side, category: vendor.category)
    end
  end

  def create
    @payment = Current.wedding.payments.build(payment_params)
    if @payment.save
      redirect_to back_path(@payment), notice: t(".created")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit; end

  def update
    if @payment.update(payment_params)
      redirect_to back_path(@payment), notice: t(".updated")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @payment.destroy!
    redirect_to back_path(@payment), notice: t(".destroyed")
  end

  def mark_paid
    @payment.mark_paid!(on: Time.current.in_time_zone(Current.wedding.time_zone).to_date)
    redirect_to back_path(@payment), notice: t(".marked_paid")
  end

  private

  def set_payment
    @payment = Current.wedding.payments.find(params[:id])
  end

  def back_path(payment)
    payment.vendor ? wedding_vendor_path(Current.wedding, payment.vendor) : wedding_budget_path(Current.wedding)
  end

  def payment_params
    permitted = params.require(:payment).permit(:label, :category, :side, :amount_rupees, :due_on, :paid_on, :notes, :vendor_id, :event_id)
    permitted[:vendor_id] = Current.wedding.vendors.find(permitted[:vendor_id]).id if permitted[:vendor_id].present?
    permitted[:event_id] = Current.wedding.events.find_by(id: permitted[:event_id])&.id if permitted.key?(:event_id)
    permitted
  end
end

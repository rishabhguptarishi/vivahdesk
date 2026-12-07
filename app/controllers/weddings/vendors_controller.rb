class Weddings::VendorsController < ApplicationController
  include WeddingScoped
  include SideFilter
  before_action :set_vendor, only: %i[show edit update destroy file remove_file]
  before_action :set_file, only: %i[file remove_file]

  def index
    scope = Current.wedding.vendors.includes(:payments)
    @status = params[:status].to_s.presence_in(Vendor::STATUSES)
    scope = scope.where(status: @status) if @status
    scope = scope.where(side: side_filter) if side_filter
    grouped = scope.order(:name).group_by(&:category)
    @groups = Planning::CATEGORIES.filter_map { |category| [ category, grouped[category] ] if grouped[category] }
  end

  def show
    @payments = @vendor.payments.order(:due_on, :id)
  end

  def new
    @vendor = Current.wedding.vendors.build(side: side_filter || "both")
  end

  def create
    @vendor = Current.wedding.vendors.build(vendor_params.merge(files: new_files))
    if @vendor.save
      redirect_to wedding_vendor_path(Current.wedding, @vendor), notice: t(".created")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit; end

  def update
    @vendor.assign_attributes(vendor_params)
    @vendor.files.attach(new_files) if new_files.any?
    if @vendor.save
      redirect_to wedding_vendor_path(Current.wedding, @vendor), notice: t(".updated")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    if @vendor.destroy
      redirect_to wedding_vendors_path(Current.wedding), notice: t(".destroyed")
    else
      redirect_to wedding_vendor_path(Current.wedding, @vendor), alert: t(".has_payments")
    end
  end

  # Files are sent through the wedding-scoped controller (as the wedding
  # export is), never through a public Active Storage URL.
  def file
    send_data @file.download, type: @file.content_type, disposition: "attachment", filename: @file.filename.to_s
  end

  def remove_file
    @file.purge_later
    redirect_to wedding_vendor_path(Current.wedding, @vendor), notice: t(".removed")
  end

  private

  def set_vendor
    @vendor = Current.wedding.vendors.find(params[:id])
  end

  def set_file
    @file = @vendor.files_attachments.find(params[:file_id])
  end

  def vendor_params
    permitted = params.require(:vendor).permit(:name, :category, :status, :side, :contact_name, :phone, :agreed_rupees, :notes, event_ids: [])
    permitted[:event_ids] = Current.wedding.events.where(id: permitted[:event_ids]).ids if permitted.key?(:event_ids)
    permitted
  end

  def new_files
    @new_files ||= Array(params.dig(:vendor, :files)).select { |f| f.respond_to?(:original_filename) }
  end
end

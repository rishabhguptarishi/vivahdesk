# Owner-only data export. Looks the wedding up through the user's own
# membership so owners can still export a wedding during its 14 days in the
# bin, which WeddingScoped (kept weddings only) would hide.
class Weddings::WeddingExportsController < ApplicationController
  before_action :set_owned_wedding

  def create
    export = @wedding.wedding_exports.create!(requested_by: Current.user)
    ExportWeddingJob.perform_later(export)
    target = @wedding.discarded_at ? weddings_path : edit_wedding_path(@wedding)
    redirect_to target, notice: t(".queued")
  end

  def download
    export = @wedding.wedding_exports.find(params[:id])
    return head :gone if export.expired?
    return head :not_found unless export.archive.attached?

    send_data export.archive.download, type: "application/zip", disposition: "attachment",
                                       filename: export.archive.filename.to_s
  end

  private

  def set_owned_wedding
    membership = Current.user.memberships.find_by!(wedding_id: params[:wedding_id])
    Current.membership = membership
    return head :forbidden unless membership.owner?

    @wedding = membership.wedding
    raise ActiveRecord::RecordNotFound if @wedding.discarded_at && @wedding.discarded_at <= Wedding::RESTORE_WINDOW.ago
  end
end

class VendorEvent < ApplicationRecord
  belongs_to :vendor
  belongs_to :event

  validates :event_id, uniqueness: { scope: :vendor_id }
  validate :event_in_vendors_wedding

  private

  def event_in_vendors_wedding
    return unless vendor && event && event.wedding_id != vendor.wedding_id

    errors.add(:event, :not_in_wedding)
  end
end

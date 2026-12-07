class Payment < ApplicationRecord
  belongs_to :wedding
  belongs_to :vendor, optional: true
  belongs_to :event, optional: true

  enum :side, Wedding::SIDES.index_with(&:itself), default: "both", validate: true
  enum :category, Planning::CATEGORIES.index_with(&:itself), validate: true

  before_validation :take_vendor_category

  validates :label, presence: true, length: { maximum: 100 }
  validates :notes, length: { maximum: 2000 }
  validates :amount_rupees, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: Planning::MAX_RUPEES }
  validate :dated
  validate :vendor_and_event_in_wedding

  scope :paid, -> { where.not(paid_on: nil) }
  scope :unpaid, -> { where(paid_on: nil) }

  def mark_paid!(on:)
    update!(paid_on: on)
  end

  private

  # A vendor's payments always sit in the vendor's category.
  def take_vendor_category
    self.category = vendor.category if vendor
  end

  def dated
    errors.add(:due_on, :blank) if due_on.nil? && paid_on.nil?
  end

  def vendor_and_event_in_wedding
    errors.add(:vendor, :invalid) if vendor && vendor.wedding_id != wedding_id
    errors.add(:event, :invalid) if event && event.wedding_id != wedding_id
  end
end

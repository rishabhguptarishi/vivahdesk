class Vendor < ApplicationRecord
  STATUSES = %w[considering booked dropped].freeze
  FILE_TYPES = %w[application/pdf image/jpeg image/png image/webp].freeze
  FILE_MAX_SIZE = 10.megabytes
  MAX_FILES = 10

  include NormalizesPhone

  belongs_to :wedding
  has_many :vendor_events, dependent: :destroy
  has_many :events, through: :vendor_events
  has_many :payments, dependent: :restrict_with_error
  has_many_attached :files

  enum :side, Wedding::SIDES.index_with(&:itself), default: "both", validate: true
  enum :status, STATUSES.index_with(&:itself), default: "considering", validate: true
  enum :category, Planning::CATEGORIES.index_with(&:itself), validate: true

  validates :name, presence: true, length: { maximum: 100 }
  validates :contact_name, length: { maximum: 100 }
  validates :notes, length: { maximum: 2000 }
  validates :agreed_rupees, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: Planning::MAX_RUPEES }, allow_nil: true
  validate :files_acceptable

  after_update :sync_payment_categories, if: :saved_change_to_category?

  private

  def sync_payment_categories
    payments.update_all(category:)
  end

  def files_acceptable
    return unless files.attached?

    errors.add(:files, :too_many, count: MAX_FILES) if files.size > MAX_FILES
    files.each do |file|
      blob = file.blob
      errors.add(:files, :content_type) unless FILE_TYPES.include?(blob.content_type)
      errors.add(:files, :too_large, size: FILE_MAX_SIZE / 1.megabyte) if blob.byte_size > FILE_MAX_SIZE
    end
  end
end

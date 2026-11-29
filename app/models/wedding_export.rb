# One requested data export: a zip built in the background, downloadable by
# owners through an authenticated route until it expires.
class WeddingExport < ApplicationRecord
  LIFETIME = 24.hours

  belongs_to :wedding
  belongs_to :requested_by, class_name: "User"
  has_one_attached :archive

  before_validation :set_expiry, on: :create

  scope :expired, -> { where(expires_at: ..Time.current) }

  def expired? = expires_at <= Time.current

  # Removes the row and its stored file.
  def purge_now!
    archive.purge
    destroy!
  end

  private

  def set_expiry
    self.expires_at ||= LIFETIME.from_now
  end
end

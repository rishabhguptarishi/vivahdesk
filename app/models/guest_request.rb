# A verified guest's ask to the hosts: add their number to a family, or let
# them join. The hosts decide it (never automatic).
class GuestRequest < ApplicationRecord
  include NormalizesPhone

  KINDS = %w[number_change join].freeze
  STATUSES = %w[pending approved declined].freeze

  belongs_to :wedding
  belongs_to :household, optional: true
  belongs_to :decided_by, class_name: "User", foreign_key: :decided_by_user_id, optional: true

  enum :kind, KINDS.index_with(&:itself), prefix: true, validate: true
  enum :status, STATUSES.index_with(&:itself), validate: true

  validates :name, presence: true, length: { maximum: 100 }
  validates :note, length: { maximum: 300 }
  validates :phone, presence: true
  validates :household, presence: true, if: :kind_number_change?, on: :create
  validates :household, absence: true, if: :kind_join?, on: :create
  validates :phone, uniqueness: { scope: :wedding_id, conditions: -> { where(status: "pending") } }, if: :pending?
  validate :household_in_wedding, on: :create

  scope :recent, -> { order(created_at: :desc, id: :desc) }

  def self.latest_for(wedding:, phone:) = where(wedding:, phone:).recent.first

  private

  def household_in_wedding
    return unless household
    errors.add(:household, :invalid) if household.wedding_id != wedding_id || household.discarded_at
  end
end

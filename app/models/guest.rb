class Guest < ApplicationRecord
  include NormalizesPhone

  AGE_GROUPS = %w[adult child infant].freeze

  belongs_to :household
  has_one :travel_plan, dependent: :destroy

  enum :age_group, AGE_GROUPS.index_with(&:itself), default: "adult", validate: true

  validates :name, presence: true, length: { maximum: 100 }
  validates :relation, length: { maximum: 50 }
  validate :single_main_contact, if: :main_contact?

  before_create :claim_main_contact

  # Organizer-added members are always reviewed; a member the family added
  # themselves waits until an organizer has looked at them.
  def reviewed? = !added_by_guest || reviewed_at.present?

  private

  def claim_main_contact
    self.main_contact = true unless household.guests.exists?
  end

  def single_main_contact
    others = Guest.where(household_id:, main_contact: true).where.not(id:)
    errors.add(:main_contact, :taken) if others.exists?
  end
end

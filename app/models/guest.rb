class Guest < ApplicationRecord
  include NormalizesPhone

  AGE_GROUPS = %w[adult child infant].freeze
  MEAL_PREFERENCES = %w[veg non_veg jain no_onion_garlic other].freeze

  belongs_to :household
  has_many :rsvps, dependent: :destroy
  has_one :travel_plan, dependent: :destroy

  enum :age_group, AGE_GROUPS.index_with(&:itself), default: "adult", validate: true
  enum :meal_preference, MEAL_PREFERENCES.index_with(&:itself), validate: { allow_nil: true }

  validates :name, presence: true, length: { maximum: 100 }
  validates :dietary_notes, length: { maximum: 500 }
  validates :relation, length: { maximum: 50 }
  validate :single_main_contact, if: :main_contact?

  before_create :claim_main_contact

  after_commit :sync_rsvps, on: %i[create destroy]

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

  def sync_rsvps = Rsvps::Sync.call(household)
end

class Guest < ApplicationRecord
  include NormalizesPhone

  AGE_GROUPS = %w[adult child infant].freeze

  belongs_to :household
  has_one :travel_plan, dependent: :destroy

  enum :age_group, AGE_GROUPS.index_with(&:itself), default: "adult", validate: true

  validates :name, presence: true, length: { maximum: 100 }
  validates :relation, length: { maximum: 50 }
  validate :single_main_contact, if: :main_contact?
  validate :phone_unique_in_wedding, if: -> { phone.present? && will_save_change_to_phone? }

  before_create :claim_main_contact
  after_commit :end_sessions_for_dropped_phone, on: %i[update destroy]

  # Organizer-added members are always reviewed; a member the family added
  # themselves waits until an organizer has looked at them.
  def reviewed? = !added_by_guest || reviewed_at.present?

  private

  # Logging in is by phone, so a number nobody in the family holds any more
  # can no longer keep a session (or its devices) alive.
  def end_sessions_for_dropped_phone
    previous = destroyed? ? phone : saved_change_to_phone&.first
    return if previous.blank?
    return if Guest.where(household_id:, phone: previous).exists?

    GuestSession.where(household_id:, phone: previous).destroy_all
  end

  def claim_main_contact
    self.main_contact = true unless household.guests.exists?
  end

  def single_main_contact
    others = Guest.where(household_id:, main_contact: true).where.not(id:)
    errors.add(:main_contact, :taken) if others.exists?
  end

  # A login number belongs to one family per wedding (members of the same
  # family may share it). Checked only when the number is added or changed,
  # so old duplicates stay editable.
  def phone_unique_in_wedding
    other = Guest.joins(:household).merge(Household.kept)
                 .where(households: { wedding_id: household.wedding_id }, phone:)
                 .where.not(household_id:).includes(:household).first
    errors.add(:phone, :taken_in_wedding, name: other.name, family: other.household.name) if other
  end
end

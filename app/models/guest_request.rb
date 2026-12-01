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

  class NotPending < StandardError; end
  class NotApprovable < StandardError; end

  def self.latest_for(wedding:, phone:) = where(wedding:, phone:).recent.first

  # Puts the requester's number on a member so it becomes a login number, and
  # marks the request approved, all in one transaction (a failure leaves it
  # pending). Raises ActiveRecord::RecordInvalid when the number is taken now.
  def approve!(by:, guest_id: nil, household_id: nil)
    transaction do
      lock!
      raise NotPending unless pending?

      guest = kind_join? ? join_guest(household_id) : number_change_guest(guest_id)
      update!(status: "approved", decided_by: by, decided_at: Time.current)
      replaced = guest.saved_change_to_phone&.first
      log_decision("request_approved", guest.household, by, "#{name}: #{PhoneNumber.mask(phone)}",
                   old_value: replaced && PhoneNumber.mask(replaced))
      guest
    end
  end

  def decline!(by:)
    transaction do
      lock!
      raise NotPending unless pending?

      update!(status: "declined", decided_by: by, decided_at: Time.current)
      log_decision("request_declined", household, by, "#{name}: #{PhoneNumber.mask(phone)}") if household
    end
  end

  private

  def number_change_guest(guest_id)
    raise NotApprovable unless household && !household.discarded_at

    if guest_id.present?
      guest = household.guests.find(guest_id)
      guest.update!(phone:)
      guest
    else
      household.guests.create!(name:, phone:, reviewed_at: Time.current)
    end
  end

  def join_guest(household_id)
    target = if household_id.present?
      wedding.households.kept.find(household_id)
    else
      wedding.households.create!(name:, side: "both")
    end
    target.guests.create!(name:, phone:, reviewed_at: Time.current)
  end

  def log_decision(kind, family, by, value, old_value: nil)
    family.rsvp_changes.create!(wedding_id:, kind:, actor_label: RsvpChange.actor_label(by), old_value:, new_value: value)
  end

  def household_in_wedding
    return unless household
    errors.add(:household, :invalid) if household.wedding_id != wedding_id || household.discarded_at
  end
end

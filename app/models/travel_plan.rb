# How a household (family plan, guest_id nil) or one member arrives and leaves.
class TravelPlan < ApplicationRecord
  TRANSPORT_MODES = %w[own_car train flight bus other].freeze

  belongs_to :household
  belongs_to :guest, optional: true

  enum :transport_mode, TRANSPORT_MODES.index_with(&:itself), validate: { allow_nil: true }

  validates :transport_number, :station, length: { maximum: 100 }
  validates :household_id, uniqueness: { conditions: -> { where(guest_id: nil) } }, if: -> { guest_id.nil? }
  validates :guest_id, uniqueness: true, allow_nil: true
  validate :departure_not_before_arrival
  validate :guest_in_household

  private

  def departure_not_before_arrival
    return unless arrival_on && departure_on && departure_on < arrival_on

    errors.add(:departure_on, :on_or_after_arrival)
  end

  def guest_in_household
    return unless guest && guest.household_id != household_id

    errors.add(:guest, :not_in_household)
  end
end

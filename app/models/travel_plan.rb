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
  validate :dates_in_window

  # Arrival and departure dates must fall in a sane window around the wedding.
  def self.date_window(wedding)
    if wedding.starts_on
      (wedding.starts_on - 60)..((wedding.ends_on || wedding.starts_on) + 60)
    else
      today = Time.current.in_time_zone(wedding.time_zone).to_date
      (today - 1.year)..(today + 3.years)
    end
  end

  private

  def dates_in_window
    window = self.class.date_window(household.wedding) if household
    return unless window

    %i[arrival_on departure_on].each do |attr|
      next unless will_save_change_to_attribute?(attr)

      date = public_send(attr)
      errors.add(attr, :out_of_window) if date && !window.cover?(date)
    end
  end

  def departure_not_before_arrival
    return unless arrival_on && departure_on && departure_on < arrival_on

    errors.add(:departure_on, :on_or_after_arrival)
  end

  def guest_in_household
    return unless guest && guest.household_id != household_id

    errors.add(:guest, :not_in_household)
  end
end

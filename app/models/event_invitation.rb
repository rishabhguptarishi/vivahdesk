class EventInvitation < ApplicationRecord
  belongs_to :household
  belongs_to :event

  validates :event_id, uniqueness: { scope: :household_id }
  validate :event_in_household_wedding

  after_commit :sync_rsvps, on: %i[create destroy]

  private

  def event_in_household_wedding
    return unless household && event && event.wedding_id != household.wedding_id

    errors.add(:event, :invalid)
  end

  def sync_rsvps = Rsvps::Sync.call(Household.find_by(id: household_id))
end

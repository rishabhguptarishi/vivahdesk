class Rsvp < ApplicationRecord
  STATUSES = %w[pending attending declined].freeze
  SOURCES = %w[guest organizer].freeze

  belongs_to :guest
  belongs_to :event
  has_many :rsvp_changes, dependent: :nullify

  enum :status, STATUSES.index_with(&:itself), default: "pending", validate: true
  enum :source, SOURCES.index_with(&:itself), prefix: true, validate: { allow_nil: true }

  validates :event_id, uniqueness: { scope: :guest_id }
  validate :event_in_guest_wedding

  private

  def event_in_guest_wedding
    return unless guest && event && event.wedding_id != guest.household.wedding_id

    errors.add(:event, :invalid)
  end
end

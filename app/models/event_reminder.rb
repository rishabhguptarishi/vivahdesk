# Proof that one channel's reminder for one event went (or was claimed) for one
# household. The unique index makes "at most once" hold even across processes.
class EventReminder < ApplicationRecord
  CHANNELS = %w[push whatsapp].freeze

  belongs_to :event
  belongs_to :household

  validates :channel, inclusion: { in: CHANNELS }
  validates :sent_at, presence: true
  validates :channel, uniqueness: { scope: %i[event_id household_id] }
end

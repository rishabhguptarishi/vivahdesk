# Append-only log of RSVP answers and household-link rotations.
class RsvpChange < ApplicationRecord
  KINDS = %w[rsvp token_regenerated response member_added member_removed travel_changed].freeze

  belongs_to :wedding
  belongs_to :household
  belongs_to :rsvp, optional: true

  enum :kind, KINDS.index_with(&:itself), validate: true

  validates :actor_label, presence: true

  # Once written, a row can't be updated or destroyed. Teardown of a household
  # or wedding uses delete_all, which bypasses this.
  def readonly? = persisted? || super
end

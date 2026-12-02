# Append-only log of family responses, member and travel changes and
# household-link rotations. `rsvp` rows are the old per-event answers, kept so
# history written before that model was removed still loads.
class RsvpChange < ApplicationRecord
  GUEST_LINK_LABEL = "guest link".freeze
  KINDS = %w[rsvp token_regenerated response member_added member_removed travel_changed
                login_number_added login_number_removed request_approved request_declined venue_changed].freeze

  belongs_to :wedding
  belongs_to :household

  enum :kind, KINDS.index_with(&:itself), validate: true

  validates :actor_label, presence: true

  # Who a change is attributed to: a signed-in organizer or the household link.
  def self.actor_label(actor)
    case actor
    when User then actor.name.presence || actor.email
    when :guest_link then GUEST_LINK_LABEL
    when GuestSession then "family (#{PhoneNumber.mask(actor.phone)})"
    else raise ArgumentError, "unknown actor: #{actor.inspect}"
    end
  end

  # Once written, a row can't be updated or destroyed. Teardown of a household
  # or wedding uses delete_all, which bypasses this.
  def readonly? = persisted? || super
end

class Household < ApplicationRecord
  include NormalizesPhone

  SIDES = %w[bride groom both].freeze
  RESPONSES = %w[pending attending declined].freeze

  belongs_to :wedding
  has_many :guests, dependent: :destroy
  has_many :event_invitations, dependent: :destroy
  has_many :events, through: :event_invitations
  has_many :rsvp_changes, dependent: :delete_all
  has_many :travel_plans, dependent: :destroy
  has_one :family_travel_plan, -> { where(guest_id: nil) }, class_name: "TravelPlan", inverse_of: :household

  accepts_nested_attributes_for :guests, allow_destroy: true,
                                reject_if: ->(attrs) { attrs["id"].blank? && attrs["name"].blank? }

  enum :side, SIDES.index_with(&:itself), default: "both", validate: true

  enum :response, RESPONSES.index_with(&:itself), default: "pending", prefix: :response, validate: true

  before_validation :assign_locale, on: :create
  before_validation :default_seats, on: :create
  before_validation :generate_token, on: :create

  validates :name, presence: true
  validates :seats_allowed, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
  validates :token, presence: true, uniqueness: true
  validates :dietary_note, length: { maximum: 500 }

  scope :kept, -> { where(discarded_at: nil) }

  # The one place the personal guest link is built.
  def guest_url
    config = Rails.configuration.x
    raise "APP_HOST is not set; it is required to build guest links" if config.app_host.blank?

    "#{config.app_protocol}://#{config.app_host}/i/#{token}"
  end

  def main_contact = guests.find_by(main_contact: true)

  def open_seats = [ seats_allowed - guests.count, 0 ].max

  # Rotates the household link; the old link stops resolving. Only a short
  # fingerprint of each token is logged, never the token itself.
  def regenerate_token!(actor:)
    label = Rsvps::Record.actor_label(actor)
    transaction do
      old = token
      generate_token
      save!
      rsvp_changes.create!(wedding_id:, kind: "token_regenerated", actor_label: label,
                           old_value: old.first(6), new_value: token.first(6))
    end
  end

  private

  # A blank seat count means "one seat per named guest" (at least one).
  def default_seats
    self.seats_allowed ||= [ guests.reject(&:marked_for_destruction?).size, 1 ].max
  end

  def assign_locale
    self.locale = wedding&.default_locale if locale.blank?
  end

  # Always server-generated; any assigned value is overwritten.
  def generate_token
    self.token = SecureRandom.urlsafe_base64(16)
  end
end

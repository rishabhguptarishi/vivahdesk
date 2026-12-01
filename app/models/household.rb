class Household < ApplicationRecord
  include NormalizesPhone

  SIDES = %w[bride groom both].freeze
  RESPONSES = %w[pending attending declined].freeze

  belongs_to :wedding
  has_many :guests, dependent: :destroy
  has_many :rsvp_changes, dependent: :delete_all
  has_many :ask_questions, dependent: :delete_all
  has_many :travel_plans, dependent: :destroy
  has_many :guest_sessions, dependent: :delete_all
  has_many :guest_requests, dependent: :nullify
  has_many :push_subscriptions, dependent: :delete_all
  has_many :event_reminders, dependent: :delete_all
  has_one :family_travel_plan, -> { where(guest_id: nil) }, class_name: "TravelPlan", inverse_of: :household

  accepts_nested_attributes_for :guests, allow_destroy: true,
                                reject_if: ->(attrs) { attrs["id"].blank? && attrs["name"].blank? }

  enum :side, SIDES.index_with(&:itself), default: "both", validate: true

  enum :response, RESPONSES.index_with(&:itself), default: "pending", prefix: :response, validate: true

  before_validation :assign_locale, on: :create

  validates :name, presence: true
  validates :dietary_note, length: { maximum: 500 }

  scope :kept, -> { where(discarded_at: nil) }

  # Soft-deletes the household; its devices stop receiving reminders at once.
  def discard!
    transaction do
      update!(discarded_at: Time.current)
      push_subscriptions.delete_all
      guest_sessions.delete_all
    end
  end

  def main_contact = guests.find_by(main_contact: true)

  # The phones of its members, which are how the family logs in.
  def login_numbers = guests.where.not(phone: nil).order(:id).pluck(:phone).uniq

  private

  def assign_locale
    self.locale = wedding&.default_locale if locale.blank?
  end
end

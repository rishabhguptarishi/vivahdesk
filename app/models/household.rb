class Household < ApplicationRecord
  SIDES = %w[bride groom both].freeze

  belongs_to :wedding
  has_many :guests, dependent: :destroy
  has_many :event_invitations, dependent: :destroy
  has_many :events, through: :event_invitations

  enum :side, SIDES.index_with(&:itself), default: "both", validate: true

  attr_readonly :token

  before_validation :assign_locale, on: :create
  before_validation :generate_token, on: :create

  validates :name, presence: true
  validates :seats_allowed, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
  validates :token, presence: true, uniqueness: true

  scope :kept, -> { where(discarded_at: nil) }

  def open_seats = [ seats_allowed - guests.count, 0 ].max

  private

  def assign_locale
    self.locale = wedding&.default_locale if locale.blank?
  end

  # Always server-generated; any assigned value is overwritten.
  def generate_token
    self.token = SecureRandom.urlsafe_base64(16)
  end
end

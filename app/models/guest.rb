class Guest < ApplicationRecord
  include NormalizesPhone

  AGE_GROUPS = %w[adult child infant].freeze
  MEAL_PREFERENCES = %w[veg non_veg jain no_onion_garlic other].freeze

  belongs_to :household
  has_many :rsvps, dependent: :destroy

  enum :age_group, AGE_GROUPS.index_with(&:itself), default: "adult", validate: true
  enum :meal_preference, MEAL_PREFERENCES.index_with(&:itself), validate: { allow_nil: true }

  validates :name, presence: true

  after_commit :sync_rsvps, on: %i[create destroy]

  private

  def sync_rsvps = Rsvps::Sync.call(household)
end

# One logged question to Ask and its answer. Asked either by a signed-in
# organizer (user) or through a household link (household), never both.
class AskQuestion < ApplicationRecord
  MAX_LENGTH = 500
  STATUSES = %w[pending answered failed refused].freeze

  belongs_to :wedding
  belongs_to :user, optional: true
  belongs_to :household, optional: true

  enum :status, STATUSES.index_with(&:itself), default: "pending", validate: true

  validates :question, presence: true, length: { maximum: MAX_LENGTH }
  validate :exactly_one_asker, on: :create

  scope :recent, -> { order(created_at: :desc, id: :desc) }

  def asker_type = user_id ? "organizer" : "guest"

  private

  def exactly_one_asker
    errors.add(:base, :exactly_one_asker) unless user_id.present? ^ household_id.present?
  end
end

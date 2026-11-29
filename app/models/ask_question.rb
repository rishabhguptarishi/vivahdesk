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

  # A question still pending this long after it was asked will never be answered
  # (a lost job, a crashed worker): it is shown, and polled, as failed.
  STALE_AFTER = 3.minutes

  def stale_pending? = pending? && created_at < STALE_AFTER.ago

  # One conditional UPDATE: an answer that landed since this copy was loaded is
  # never overwritten. Either way the copy reflects the stored row afterwards.
  def expire_if_stale!
    return self unless stale_pending?

    self.class.where(id:, status: "pending").update_all(status: "failed", answer: I18n.t("ask.fallback.stale")) # rubocop:disable Rails/SkipsModelValidations
    reload
  end

  def asker_type = user_id ? "organizer" : "guest"

  private

  def exactly_one_asker
    errors.add(:base, :exactly_one_asker) unless user_id.present? ^ household_id.present?
  end
end

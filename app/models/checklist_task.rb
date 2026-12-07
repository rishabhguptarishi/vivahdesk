class ChecklistTask < ApplicationRecord
  belongs_to :wedding
  belongs_to :event, optional: true
  belongs_to :vendor, optional: true
  belongs_to :membership, optional: true
  belongs_to :done_by, class_name: "User", optional: true

  enum :side, Wedding::SIDES.index_with(&:itself), default: "both", validate: true

  validates :title, presence: true, length: { maximum: 200 }
  validates :notes, length: { maximum: 2000 }
  validates :assignee_name, length: { maximum: 100 }
  validate :links_in_wedding

  scope :open, -> { where(done_at: nil) }
  scope :done, -> { where.not(done_at: nil) }
  scope :ordered, -> { order(Arel.sql("due_on ASC NULLS LAST"), :id) }

  # A team member's name is copied, so it survives the member leaving.
  def assign(membership, name)
    self.membership = membership
    self.assignee_name = membership ? membership.user.name : name.to_s.strip.presence
  end

  def done?
    done_at.present?
  end

  def toggle!(by:)
    if done?
      update!(done_at: nil, done_by: nil)
    else
      update!(done_at: Time.current, done_by: by)
    end
  end

  def overdue?(today)
    !done? && due_on.present? && due_on < today
  end

  private

  def links_in_wedding
    errors.add(:event, :invalid) if event && event.wedding_id != wedding_id
    errors.add(:vendor, :invalid) if vendor && vendor.wedding_id != wedding_id
    errors.add(:membership, :invalid) if membership && membership.wedding_id != wedding_id
  end
end

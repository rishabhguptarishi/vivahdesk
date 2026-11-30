class Event < ApplicationRecord
  KINDS = %w[mehendi haldi sangeet ceremony reception other].freeze

  belongs_to :wedding
  has_many :menu_items, -> { order(:position, :id) }, dependent: :destroy
  has_many :event_reminders, dependent: :delete_all

  enum :kind, KINDS.index_with(&:itself), default: "other", validate: true

  validates :name, :starts_at, presence: true
  validates :remind_minutes_before, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 10_080 }
  validates :map_url, format: { with: %r{\Ahttps?://\S+\z}i }, allow_blank: true
  validate :ends_at_not_before_starts_at

  before_create :assign_position
  after_destroy :close_gap

  # The wedding's `events` association is ordered by position.
  def self.ordered = order(:position, :id)

  # Unsaved, hidden copy; the caller decides whether to save it.
  def duplicate
    copy = dup
    copy.name = I18n.t("events.copy_name", name: name)
    copy.visible_to_guests = false
    copy.position = nil
    copy
  end

  # Moves to a 1-based position within the wedding, renumbering without gaps.
  def move_to(new_position)
    transaction do
      wedding.lock!
      siblings = wedding.events.where.not(id: id).to_a
      index = new_position.to_i.clamp(1, siblings.size + 1) - 1
      siblings.insert(index, self).each.with_index(1) do |event, pos|
        event.update_columns(position: pos) unless event.position == pos
      end
    end
  end

  def local_starts_on
    starts_at.in_time_zone(wedding.time_zone).to_date
  end

  private

  def assign_position
    self.position = wedding.events.unscope(:order).maximum(:position).to_i + 1
  end

  def close_gap
    wedding.events.unscope(:order).where("position > ?", position).update_all("position = position - 1")
  end

  def ends_at_not_before_starts_at
    return unless starts_at && ends_at && ends_at < starts_at

    errors.add(:ends_at, :on_or_after_start)
  end
end

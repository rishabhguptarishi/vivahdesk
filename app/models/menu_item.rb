class MenuItem < ApplicationRecord
  COURSES = %w[starters mains breads rice desserts drinks live_counter other].freeze
  DIETS = %w[veg non_veg jain vegan].freeze

  belongs_to :event

  enum :course, COURSES.index_with(&:itself), validate: true
  enum :diet, DIETS.index_with(&:itself), validate: true

  validates :name, presence: true, length: { maximum: 100 }

  before_create :assign_position
  after_destroy :close_gap

  # Moves to a 1-based position within the event's menu, renumbering without gaps.
  def move_to(new_position)
    transaction do
      event.lock!
      siblings = event.menu_items.where.not(id: id).to_a
      index = new_position.to_i.clamp(1, siblings.size + 1) - 1
      siblings.insert(index, self).each.with_index(1) do |item, pos|
        item.update_columns(position: pos) unless item.position == pos
      end
    end
  end

  private

  def assign_position
    self.position = event.menu_items.unscope(:order).maximum(:position).to_i + 1
  end

  def close_gap
    event.menu_items.unscope(:order).where("position > ?", position).update_all("position = position - 1")
  end
end

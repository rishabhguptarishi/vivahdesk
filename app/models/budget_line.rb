# The planned amount for one category on one side of a wedding.
class BudgetLine < ApplicationRecord
  belongs_to :wedding

  enum :side, Wedding::SIDES.index_with(&:itself), default: "both", validate: true
  enum :category, Planning::CATEGORIES.index_with(&:itself), validate: true

  validates :planned_rupees, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: Planning::MAX_RUPEES }
  validates :category, uniqueness: { scope: %i[wedding_id side] }
end

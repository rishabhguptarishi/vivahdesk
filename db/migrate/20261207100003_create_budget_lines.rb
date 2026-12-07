class CreateBudgetLines < ActiveRecord::Migration[8.1]
  CATEGORIES = %w[venue catering decor photography makeup mehendi music pandit outfits jewellery invitations gifts travel other].freeze

  def change
    create_table :budget_lines do |t|
      t.references :wedding, null: false, foreign_key: true, index: false
      t.string :category, null: false
      t.string :side, null: false, default: "both"
      t.bigint :planned_rupees, null: false

      t.timestamps
    end
    add_index :budget_lines, %i[wedding_id category side], unique: true
    add_check_constraint :budget_lines, "category IN (#{CATEGORIES.map { |c| "'#{c}'" }.join(', ')})", name: "budget_lines_category_check"
    add_check_constraint :budget_lines, "side IN ('bride', 'groom', 'both')", name: "budget_lines_side_check"
    add_check_constraint :budget_lines, "planned_rupees BETWEEN 1 AND 1000000000", name: "budget_lines_planned_rupees_check"
  end
end

class CreatePayments < ActiveRecord::Migration[8.1]
  CATEGORIES = %w[venue catering decor photography makeup mehendi music pandit outfits jewellery invitations gifts travel other].freeze

  def change
    create_table :payments do |t|
      t.references :wedding, null: false, foreign_key: true, index: false
      t.references :vendor, foreign_key: true
      t.references :event, foreign_key: { on_delete: :nullify }
      t.string :label, null: false, limit: 100
      t.string :category, null: false
      t.string :side, null: false, default: "both"
      t.bigint :amount_rupees, null: false
      t.date :due_on
      t.date :paid_on
      t.text :notes

      t.timestamps
    end
    add_index :payments, %i[wedding_id paid_on]
    add_check_constraint :payments, "category IN (#{CATEGORIES.map { |c| "'#{c}'" }.join(', ')})", name: "payments_category_check"
    add_check_constraint :payments, "side IN ('bride', 'groom', 'both')", name: "payments_side_check"
    add_check_constraint :payments, "amount_rupees BETWEEN 1 AND 1000000000", name: "payments_amount_rupees_check"
    add_check_constraint :payments, "due_on IS NOT NULL OR paid_on IS NOT NULL", name: "payments_date_check"
  end
end

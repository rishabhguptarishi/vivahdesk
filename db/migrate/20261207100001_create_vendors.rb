class CreateVendors < ActiveRecord::Migration[8.1]
  CATEGORIES = %w[venue catering decor photography makeup mehendi music pandit outfits jewellery invitations gifts travel other].freeze

  def change
    create_table :vendors do |t|
      t.references :wedding, null: false, foreign_key: true, index: false
      t.string :name, null: false, limit: 100
      t.string :category, null: false
      t.string :contact_name, limit: 100
      t.string :phone
      t.text :notes
      t.string :side, null: false, default: "both"
      t.string :status, null: false, default: "considering"
      t.bigint :agreed_rupees

      t.timestamps
    end
    add_index :vendors, %i[wedding_id category]
    add_check_constraint :vendors, "category IN (#{CATEGORIES.map { |c| "'#{c}'" }.join(', ')})", name: "vendors_category_check"
    add_check_constraint :vendors, "status IN ('considering', 'booked', 'dropped')", name: "vendors_status_check"
    add_check_constraint :vendors, "side IN ('bride', 'groom', 'both')", name: "vendors_side_check"
    add_check_constraint :vendors, "agreed_rupees IS NULL OR agreed_rupees BETWEEN 1 AND 1000000000", name: "vendors_agreed_rupees_check"

    create_table :vendor_events do |t|
      t.references :vendor, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :event, null: false, foreign_key: { on_delete: :cascade }

      t.timestamps
    end
    add_index :vendor_events, %i[vendor_id event_id], unique: true
  end
end

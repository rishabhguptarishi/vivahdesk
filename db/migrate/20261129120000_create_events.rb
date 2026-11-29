class CreateEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :events do |t|
      t.references :wedding, null: false, foreign_key: true
      t.string :name, null: false
      t.string :kind, null: false, default: "other"
      t.datetime :starts_at, null: false
      t.datetime :ends_at
      t.string :venue_name
      t.text :address
      t.string :map_url
      t.string :dress_code
      t.text :notes
      t.integer :position, null: false
      t.boolean :visible_to_guests, null: false, default: true

      t.timestamps
    end
    add_index :events, %i[wedding_id position]
  end
end

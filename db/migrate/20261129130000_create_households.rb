class CreateHouseholds < ActiveRecord::Migration[8.1]
  def change
    create_table :households do |t|
      t.references :wedding, null: false, foreign_key: true
      t.string :name, null: false
      t.string :side, null: false, default: "both"
      t.string :phone
      t.text :notes
      t.integer :seats_allowed, null: false, default: 1
      t.string :locale, null: false
      t.string :token, null: false
      t.datetime :link_shared_at
      t.datetime :discarded_at

      t.timestamps
    end
    add_index :households, :token, unique: true
    add_index :households, %i[wedding_id discarded_at]
  end
end

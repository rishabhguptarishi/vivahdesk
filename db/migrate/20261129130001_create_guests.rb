class CreateGuests < ActiveRecord::Migration[8.1]
  def change
    create_table :guests do |t|
      t.references :household, null: false, foreign_key: true
      t.string :name, null: false
      t.string :age_group, null: false, default: "adult"
      t.string :meal_preference
      t.text :dietary_notes
      t.string :phone

      t.timestamps
    end
  end
end

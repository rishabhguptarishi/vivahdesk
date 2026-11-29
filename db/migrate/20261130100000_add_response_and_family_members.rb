class AddResponseAndFamilyMembers < ActiveRecord::Migration[8.1]
  def up
    change_table :households, bulk: true do |t|
      t.string :response, null: false, default: "pending"
      t.datetime :responded_at
      t.text :dietary_note
      t.boolean :whatsapp_reminders, null: false, default: true
    end

    change_table :guests, bulk: true do |t|
      t.string :relation
      t.boolean :added_by_guest, null: false, default: false
      t.datetime :reviewed_at
      t.boolean :main_contact, null: false, default: false
    end

    add_index :guests, :household_id, unique: true, where: "main_contact", name: "index_guests_one_main_contact_per_household"

    # Existing households: the lowest-id guest becomes the main contact.
    execute <<~SQL.squish
      UPDATE guests SET main_contact = TRUE
      WHERE id IN (SELECT MIN(id) FROM guests GROUP BY household_id)
    SQL
  end

  def down
    remove_index :guests, name: "index_guests_one_main_contact_per_household"
    remove_columns :guests, :relation, :added_by_guest, :reviewed_at, :main_contact
    remove_columns :households, :response, :responded_at, :dietary_note, :whatsapp_reminders
  end
end

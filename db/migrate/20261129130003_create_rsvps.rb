class CreateRsvps < ActiveRecord::Migration[8.1]
  def change
    create_table :rsvps do |t|
      t.references :guest, null: false, foreign_key: true
      t.references :event, null: false, foreign_key: true
      t.string :status, null: false, default: "pending"
      t.string :source
      t.datetime :responded_at
      t.string :last_changed_by

      t.timestamps
    end
    add_index :rsvps, %i[guest_id event_id], unique: true
  end
end

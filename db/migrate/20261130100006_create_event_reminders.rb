class CreateEventReminders < ActiveRecord::Migration[8.1]
  def change
    create_table :event_reminders do |t|
      t.references :event, null: false, foreign_key: true
      t.references :household, null: false, foreign_key: true
      t.string :channel, null: false
      t.datetime :sent_at, null: false
      t.timestamps
    end
    add_index :event_reminders, %i[event_id household_id channel], unique: true, name: "index_event_reminders_uniqueness"
    add_check_constraint :event_reminders, "channel IN ('push', 'whatsapp')", name: "event_reminders_channel_check"
  end
end

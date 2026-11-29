class CreateRsvpChanges < ActiveRecord::Migration[8.1]
  def change
    create_table :rsvp_changes do |t|
      t.references :wedding, null: false, foreign_key: true
      t.references :household, null: false, foreign_key: true
      t.references :rsvp, foreign_key: { on_delete: :nullify }
      t.string :kind, null: false
      t.string :actor_label, null: false
      t.string :old_value
      t.string :new_value

      t.timestamps
    end
  end
end

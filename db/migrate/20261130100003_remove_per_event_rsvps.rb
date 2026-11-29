# The per-event RSVP model is replaced by one family response (households.response)
# with its members (guests) and travel plans. Old `rsvp` rows in rsvp_changes stay
# as plain history; they just lose the link to the deleted answer.
class RemovePerEventRsvps < ActiveRecord::Migration[8.1]
  def up
    remove_reference :rsvp_changes, :rsvp, foreign_key: true, index: true
    drop_table :rsvps
    drop_table :event_invitations
    remove_column :households, :seats_allowed
    remove_column :guests, :meal_preference
    remove_column :guests, :dietary_notes
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end

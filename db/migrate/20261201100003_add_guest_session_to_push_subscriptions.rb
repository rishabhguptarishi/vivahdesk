class AddGuestSessionToPushSubscriptions < ActiveRecord::Migration[8.1]
  def up
    # Existing subscriptions were made through old per-family links.
    execute("DELETE FROM push_subscriptions")
    add_reference :push_subscriptions, :guest_session, foreign_key: { on_delete: :cascade }
  end

  def down
    remove_reference :push_subscriptions, :guest_session, foreign_key: true
  end
end

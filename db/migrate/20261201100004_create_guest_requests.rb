class CreateGuestRequests < ActiveRecord::Migration[8.1]
  def change
    create_table :guest_requests do |t|
      t.references :wedding, null: false, foreign_key: true, index: false
      t.string :kind, null: false
      t.string :phone, null: false
      t.string :name, null: false
      t.text :note
      t.references :household, foreign_key: true
      t.string :status, null: false, default: "pending"
      t.references :decided_by_user, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :decided_at
      t.timestamps
      t.index %i[wedding_id phone], unique: true, where: "status = 'pending'",
                                    name: "index_guest_requests_one_pending_per_phone"
      t.index %i[wedding_id status]
    end
  end
end

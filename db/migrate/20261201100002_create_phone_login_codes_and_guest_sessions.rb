class CreatePhoneLoginCodesAndGuestSessions < ActiveRecord::Migration[8.1]
  def change
    create_table :phone_login_codes do |t|
      t.references :wedding, null: false, foreign_key: true, index: false
      t.string :phone, null: false
      t.string :code_digest
      t.string :salt
      t.datetime :expires_at, null: false
      t.integer :attempts, null: false, default: 0
      t.datetime :used_at
      t.timestamps
      t.index %i[wedding_id phone]
    end

    create_table :guest_sessions do |t|
      t.references :wedding, null: false, foreign_key: true
      t.references :household, null: false, foreign_key: true, index: false
      t.string :phone, null: false
      t.string :user_agent
      t.string :ip_address
      t.datetime :last_seen_at, null: false
      t.timestamps
      t.index %i[household_id phone]
      t.index :last_seen_at
    end
  end
end

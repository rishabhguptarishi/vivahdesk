class CreateMemberInvites < ActiveRecord::Migration[8.1]
  def change
    create_table :member_invites do |t|
      t.references :wedding, null: false, foreign_key: true
      t.references :invited_by, null: false, foreign_key: { to_table: :users }
      t.string :email, null: false
      t.string :role, null: false, default: "organizer"
      t.string :token_digest, null: false
      t.datetime :expires_at, null: false
      t.datetime :accepted_at

      t.timestamps
    end
    add_index :member_invites, :token_digest, unique: true
  end
end

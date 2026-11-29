class CreateMemberships < ActiveRecord::Migration[8.1]
  def change
    create_table :memberships do |t|
      t.references :user, null: false, foreign_key: true
      t.references :wedding, null: false, foreign_key: true
      t.string :role, null: false, default: "organizer"
      t.string :label

      t.timestamps
    end
    add_index :memberships, %i[user_id wedding_id], unique: true
  end
end

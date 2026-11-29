class CreateLoginCodes < ActiveRecord::Migration[8.1]
  def change
    create_table :login_codes do |t|
      t.string :email, null: false
      t.string :code_digest, null: false
      t.string :salt, null: false
      t.datetime :expires_at, null: false
      t.integer :attempts, null: false, default: 0
      t.datetime :used_at

      t.timestamps
    end
    add_index :login_codes, :email
  end
end

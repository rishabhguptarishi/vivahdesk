class CreateWeddingExports < ActiveRecord::Migration[8.1]
  def change
    create_table :wedding_exports do |t|
      t.references :wedding, null: false, foreign_key: true
      t.references :requested_by, null: false, foreign_key: { to_table: :users }
      t.datetime :expires_at, null: false
      t.timestamps
    end
    add_index :wedding_exports, :expires_at
  end
end

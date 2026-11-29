class CreateMenuItems < ActiveRecord::Migration[8.1]
  def change
    create_table :menu_items do |t|
      t.references :event, null: false, foreign_key: true, index: false
      t.string :course, null: false
      t.string :name, null: false, limit: 100
      t.string :diet, null: false
      t.integer :position, null: false

      t.timestamps
    end
    add_index :menu_items, %i[event_id position]
  end
end

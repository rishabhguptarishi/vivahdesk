class CreateChecklistTasks < ActiveRecord::Migration[8.1]
  def change
    create_table :checklist_tasks do |t|
      t.references :wedding, null: false, foreign_key: true, index: false
      t.references :event, foreign_key: { on_delete: :nullify }
      t.references :vendor, foreign_key: { on_delete: :nullify }
      t.references :membership, foreign_key: { on_delete: :nullify }
      t.references :done_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :title, null: false, limit: 200
      t.text :notes
      t.date :due_on
      t.string :side, null: false, default: "both"
      t.string :assignee_name, limit: 100
      t.string :template_key
      t.datetime :done_at

      t.timestamps
    end
    add_index :checklist_tasks, %i[wedding_id due_on]
    add_index :checklist_tasks, %i[wedding_id template_key], unique: true, where: "template_key IS NOT NULL",
              name: "index_checklist_tasks_on_wedding_id_and_template_key"
    add_check_constraint :checklist_tasks, "side IN ('bride', 'groom', 'both')", name: "checklist_tasks_side_check"
  end
end

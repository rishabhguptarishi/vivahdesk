class CreateAskQuestions < ActiveRecord::Migration[8.1]
  def change
    create_table :ask_questions do |t|
      t.references :wedding, null: false, foreign_key: true
      t.references :user, foreign_key: true
      t.references :household, foreign_key: true
      t.string :question, limit: 500, null: false
      t.text :answer
      t.jsonb :tools_used, null: false, default: []
      t.integer :input_tokens, null: false, default: 0
      t.integer :output_tokens, null: false, default: 0
      t.string :status, null: false, default: "pending"
      t.timestamps
    end
    add_check_constraint :ask_questions, "status IN ('pending', 'answered', 'failed', 'refused')", name: "ask_questions_status_check"
  end
end

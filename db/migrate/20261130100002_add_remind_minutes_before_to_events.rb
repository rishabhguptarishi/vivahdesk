class AddRemindMinutesBeforeToEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :events, :remind_minutes_before, :integer, null: false, default: 30
  end
end

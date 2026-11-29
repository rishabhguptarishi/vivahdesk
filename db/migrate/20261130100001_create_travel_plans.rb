class CreateTravelPlans < ActiveRecord::Migration[8.1]
  def change
    create_table :travel_plans do |t|
      t.references :household, null: false, foreign_key: true
      t.references :guest, foreign_key: true, index: { unique: true }
      t.date :arrival_on
      t.time :arrival_time
      t.date :departure_on
      t.time :departure_time
      t.string :transport_mode
      t.string :transport_number
      t.string :station
      t.boolean :needs_parking, null: false, default: false

      t.timestamps
    end

    add_index :travel_plans, :household_id, unique: true, where: "guest_id IS NULL",
                                             name: "index_travel_plans_one_family_plan_per_household"
  end
end

class CreateWeddings < ActiveRecord::Migration[8.1]
  def change
    create_table :weddings do |t|
      t.string :title, null: false
      t.string :slug, null: false
      t.string :time_zone, null: false, default: "Asia/Kolkata"
      t.string :default_locale, null: false, default: "en"
      t.date :starts_on, null: false
      t.date :ends_on, null: false
      t.date :rsvp_deadline_on
      t.string :bride_side_label
      t.string :groom_side_label
      t.text :whatsapp_template
      t.datetime :discarded_at

      t.timestamps
    end
    add_index :weddings, :slug, unique: true
    add_index :weddings, :discarded_at
  end
end

class AddAddressToWeddingsAndPlaceToEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :weddings, :address, :text
    add_column :weddings, :place_id, :string
    add_column :events, :place_id, :string
    remove_column :events, :map_url, :string
  end
end

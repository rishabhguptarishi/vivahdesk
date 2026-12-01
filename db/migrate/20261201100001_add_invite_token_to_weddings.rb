class AddInviteTokenToWeddings < ActiveRecord::Migration[8.1]
  def up
    add_column :weddings, :invite_token, :string
    execute("SELECT id FROM weddings").each do |row|
      execute("UPDATE weddings SET invite_token = #{quote(SecureRandom.urlsafe_base64(16))} WHERE id = #{row['id'].to_i}")
    end
    change_column_null :weddings, :invite_token, false
    add_index :weddings, :invite_token, unique: true
    add_index :guests, :phone
  end

  def down
    remove_index :guests, :phone
    remove_column :weddings, :invite_token
  end
end

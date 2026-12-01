# Guests log in through the wedding's one invite link now, so the per-family
# secret link and its "shared" marker go. Rolling back re-adds the columns as
# nullable (old tokens are gone for good), so the unique index still holds.
class RemoveHouseholdLinks < ActiveRecord::Migration[8.1]
  def change
    remove_index :households, :token, unique: true
    remove_column :households, :token, :string
    remove_column :households, :link_shared_at, :datetime
  end
end

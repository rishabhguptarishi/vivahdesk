class CopyHouseholdPhoneToMainContact < ActiveRecord::Migration[8.1]
  def up
    copy_phones
  end

  def down; end

  # The family phone becomes the main contact's login number, unless that number
  # is already on another member of the same wedding.
  def copy_phones
    execute(<<~SQL.squish)
      UPDATE guests
      SET phone = households.phone
      FROM households
      WHERE guests.household_id = households.id
        AND guests.main_contact
        AND guests.phone IS NULL
        AND households.phone IS NOT NULL AND households.phone <> ''
        AND NOT EXISTS (
          SELECT 1 FROM guests other
          JOIN households other_households ON other_households.id = other.household_id
          WHERE other_households.wedding_id = households.wedding_id
            AND other.phone = households.phone
        )
    SQL
  end
end

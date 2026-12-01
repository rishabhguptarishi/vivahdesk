require "rails_helper"
require Rails.root.join("db/migrate/20261201100005_copy_household_phone_to_main_contact.rb")

RSpec.describe CopyHouseholdPhoneToMainContact do
  it "copies the family phone onto a main contact without one" do
    household = create(:household, phone: "+919876543210")
    main = create(:guest, household:)
    other = create(:guest, household:)
    described_class.new.copy_phones
    expect(main.reload.phone).to eq("+919876543210")
    expect(other.reload.phone).to be_nil
  end

  it "skips a number already on another member of the same wedding" do
    household = create(:household, phone: "+919876543210")
    other_household = create(:household, wedding: household.wedding)
    create(:guest, household: other_household, phone: "+919876543210")
    main = create(:guest, household:)
    described_class.new.copy_phones
    expect(main.reload.phone).to be_nil
  end

  it "leaves a main contact that already has a phone" do
    household = create(:household, phone: "+919876543210")
    main = create(:guest, household:, phone: "+919811111111")
    described_class.new.copy_phones
    expect(main.reload.phone).to eq("+919811111111")
  end

  it "gives a phone shared by two families in one wedding only to the lower-id household" do
    first = create(:household, phone: "+919876543210")
    second = create(:household, wedding: first.wedding, phone: "+919876543210")
    first_main = create(:guest, household: first)
    second_main = create(:guest, household: second)
    described_class.new.copy_phones
    expect(first_main.reload.phone).to eq("+919876543210")
    expect(second_main.reload.phone).to be_nil
  end
end

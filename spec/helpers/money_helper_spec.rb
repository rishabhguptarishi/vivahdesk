require "rails_helper"

RSpec.describe MoneyHelper, type: :helper do
  it "groups in the Indian way" do
    expect(helper.rupees(0)).to eq("₹0")
    expect(helper.rupees(999)).to eq("₹999")
    expect(helper.rupees(1000)).to eq("₹1,000")
    expect(helper.rupees(150000)).to eq("₹1,50,000")
    expect(helper.rupees(12345678)).to eq("₹1,23,45,678")
    expect(helper.rupees(-20000)).to eq("-₹20,000")
  end
end

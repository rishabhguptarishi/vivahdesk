FactoryBot.define do
  factory :travel_plan do
    household
    arrival_on { Date.new(2027, 2, 10) }
    departure_on { Date.new(2027, 2, 15) }
    transport_mode { "train" }
  end
end

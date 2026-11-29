FactoryBot.define do
  factory :event do
    wedding
    sequence(:name) { |n| "Event #{n}" }
    kind { "sangeet" }
    starts_at { Time.utc(2027, 2, 10, 13, 0) }
  end
end

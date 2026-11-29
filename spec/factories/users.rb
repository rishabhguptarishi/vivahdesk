FactoryBot.define do
  factory :user do
    sequence(:email) { |n| "organizer#{n}@example.com" }
    name { "Asha Organizer" }
  end
end

FactoryBot.define do
  factory :wedding do
    sequence(:title) { |n| "Asha & Ravi #{n}" }
    starts_on { Date.new(2027, 2, 12) }
    ends_on { Date.new(2027, 2, 14) }
  end

  factory :membership do
    user
    wedding
    role { "owner" }
  end
end

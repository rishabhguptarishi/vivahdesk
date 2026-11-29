FactoryBot.define do
  factory :menu_item do
    event
    course { "mains" }
    sequence(:name) { |n| "Dish #{n}" }
    diet { "veg" }
  end
end

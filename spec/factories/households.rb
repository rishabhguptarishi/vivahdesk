FactoryBot.define do
  factory :household do
    wedding
    sequence(:name) { |n| "Sharma family #{n}" }
    side { "bride" }
  end

  factory :guest do
    household
    sequence(:name) { |n| "Guest #{n}" }
    age_group { "adult" }
  end
end

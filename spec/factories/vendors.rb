FactoryBot.define do
  factory :vendor do
    wedding
    sequence(:name) { |n| "Vendor #{n}" }
    category { "catering" }
  end
end

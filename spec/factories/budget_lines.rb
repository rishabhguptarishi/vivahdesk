FactoryBot.define do
  factory :budget_line do
    wedding
    category { "catering" }
    planned_rupees { 100_000 }
  end
end

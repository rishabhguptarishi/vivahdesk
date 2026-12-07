FactoryBot.define do
  factory :checklist_task do
    wedding
    sequence(:title) { |n| "Task #{n}" }
  end
end
